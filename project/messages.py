# Copyright (c) 2026 Jody Scott
# SPDX-License-Identifier: Apache-2.0
"""Local project mailbox. Only the supervisor and its child monitors open the database."""
import ctypes
import json
import os
from pathlib import Path
import signal
import socket
import sqlite3
import struct
import subprocess
import sys
import time


def journal(root):
    directory = root / "messages"
    directory.mkdir(mode=0o700, exist_ok=True)
    db = sqlite3.connect(directory / "history.sqlite", isolation_level="IMMEDIATE")
    db.row_factory = sqlite3.Row
    db.executescript("""
        CREATE TABLE IF NOT EXISTS active (worker TEXT PRIMARY KEY, task TEXT UNIQUE);
        CREATE TABLE IF NOT EXISTS events (
            id INTEGER PRIMARY KEY, at INTEGER, task TEXT, worker TEXT,
            kind TEXT, sender TEXT, recipient TEXT, body TEXT, ref TEXT, sent REAL);
        CREATE INDEX IF NOT EXISTS replies ON events(ref);
        CREATE VIEW IF NOT EXISTS pending AS
            SELECT * FROM events m WHERE kind='send' AND NOT EXISTS
              (SELECT 1 FROM events a WHERE a.ref='m-'||m.id AND a.kind='ack');
    """)
    return db


def record(db, task, worker, kind, sender='supervisor', to='parent', body='', ref=None):
    cur = db.execute('INSERT INTO events VALUES(NULL,?,?,?,?,?,?,?,?,?)',
                     (int(time.time()), task, worker, kind, sender, to, body, ref, time.monotonic()))
    return f'm-{cur.lastrowid}'


def command(db, args, child=None):
    if not isinstance(args, list) or not all(isinstance(x, str) for x in args):
        raise ValueError('invalid request')
    actor = child['worker'] if child else 'parent'
    if len(args) == 4 and args[:2] == ['send', '--to']:
        to, body = args[2:]
        if not body.strip() or len(body.encode()) > 4096:
            raise ValueError('message must contain 1 to 4096 bytes')
        if child and to != 'parent':
            raise ValueError('children may only reply to parent')
        db.execute('BEGIN IMMEDIATE')
        target = child or db.execute('SELECT * FROM active WHERE worker=?', (to,)).fetchone()
        if not target:
            raise ValueError('no active child with that name')
        return record(db, target['task'], target['worker'], 'send', actor, to, body)
    if len(args) == 2 and args[0] == 'ack':
        db.execute('BEGIN IMMEDIATE')
        msg = db.execute("SELECT * FROM events WHERE kind='send' AND 'm-'||id=? AND recipient=?",
                         (args[1], actor)).fetchone()
        if not msg or (child and child['task'] != msg['task']):
            raise ValueError('no such message for this recipient')
        if not db.execute("SELECT 1 FROM events WHERE ref=? AND kind='ack'", (args[1],)).fetchone():
            record(db, msg['task'], msg['worker'], 'ack', actor, msg['sender'], ref=args[1])
        return args[1]
    if args in (['history'], ['inbox']):
        query = "SELECT * FROM events WHERE 1" if args[0] == 'history' else "SELECT * FROM pending WHERE recipient=:actor"
        if child:
            query += " AND task=:task"
        rows = db.execute(query + ' ORDER BY id', {'actor': actor, 'task': child and child['task']})
        result = []
        for row in rows:
            item = dict(row)
            item.pop('sent')
            item['id'] = f"m-{row['id']}"
            result.append(item)
        return json.dumps(result, ensure_ascii=False)
    raise ValueError('expected send --to NAME TEXT, inbox, history or ack m-ID')


def client(args):
    with socket.socket(socket.AF_UNIX) as conn:
        conn.settimeout(10)
        if 'LOOPER_CHILD_MAIL' not in os.environ:
            raise ValueError('no child mailbox')
        conn.connect('\0' + os.environ['LOOPER_CHILD_MAIL'])
        conn.sendall(json.dumps(args).encode() + b'\n')
        with conn.makefile('rb') as stream:
            ok, text = json.load(stream)
        if not ok:
            raise ValueError(text)
        print(text)


def descendant(pid, leader):
    # Children share a UID. Bind the caller to this worker's process tree.
    while pid > 1:
        if pid == leader:
            return True
        stat = Path(f'/proc/{pid}/stat').read_text()
        pid = int(stat.rsplit(')', 1)[1].split()[1])
    return False


def serve(server, db, child, leader, deadline):
    conn, _ = server.accept()
    with conn:
        conn.settimeout(0.25)
        try:
            pid, _, _ = struct.unpack('3i', conn.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
            if not descendant(pid, leader):
                raise ValueError('wrong child')
            with conn.makefile('rb') as stream:
                args = json.loads(stream.readline(65536))
            if deadline is not None and time.monotonic() >= deadline:
                raise ValueError('acknowledgment interval expired')
            with db:
                answer = command(db, args, child)
            reply = [True, answer]
        except (ValueError, OSError) as error:
            reply = [False, str(error)]
        conn.sendall(json.dumps(reply).encode())


def stop_tree(proc):
    # The monitor is a Linux subreaper. Even detached grandchildren are
    # adopted here when their parent exits. Never replace a live writer.
    if proc.poll() is None:
        try:
            os.killpg(proc.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
    children = Path(f'/proc/self/task/{os.getpid()}/children')
    while True:
        try:
            if os.waitpid(-1, os.WNOHANG)[0]:
                continue
        except ChildProcessError:
            return
        for pid in children.read_text().split():
            try:
                os.kill(int(pid), signal.SIGKILL)
            except ProcessLookupError:
                pass
        time.sleep(0.02)


def watch(db, root, task, worker, interval, argv):
    # PR_SET_CHILD_SUBREAPER
    if ctypes.CDLL(None).prctl(36, 1, 0, 0, 0):
        raise RuntimeError('cannot supervise orphaned descendants')
    stopping = False

    def stop(*_):
        nonlocal stopping
        stopping = True

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    prompt = (f"You are child {worker}. Keep your main thread free. Run long tasks in the background. "
              f"Check looper-vm project inbox immediately and frequently. Within {interval} seconds of "
              "each message, run looper-vm project ack m-ID. Reply with looper-vm project send --to parent TEXT. "
              "On restart inspect looper-vm project history and existing work before resuming. "
              "Keep messages local and out of checkpoints.\n").encode() + sys.stdin.buffer.read()
    child = dict(worker=worker, task=task)
    interval = int(interval)
    address = 'looper-' + task
    with socket.socket(socket.AF_UNIX) as server:
        server.bind('\0' + address)
        server.listen()
        server.settimeout(0.2)
        try:
            while not stopping and json.loads((root / 'control.json').read_text())['state'] == 'RUN':
                started = time.monotonic()
                with os.fdopen(os.memfd_create('looper-prompt'), 'w+b') as source:
                    source.write(prompt)
                    source.seek(0)
                    proc = subprocess.Popen(argv, stdin=source, start_new_session=True,
                                            env=dict(os.environ, LOOPER_CHILD_MAIL=address))
                try:
                    with db:
                        db.execute('INSERT INTO active VALUES(?,?) ON CONFLICT(task) DO NOTHING', (worker, task))
                        record(db, task, worker, 'start')
                    while not stopping:
                        # Serialize the final inbox check with sends to an exiting worker.
                        with db:
                            exited = proc.poll() is not None
                            if exited:
                                db.execute('BEGIN IMMEDIATE')
                            row = db.execute('SELECT id,sent FROM pending WHERE task=? AND recipient=? ORDER BY id LIMIT 1',
                                             (task, worker)).fetchone()
                            if exited and not row:
                                db.execute('DELETE FROM active WHERE task=?', (task,))
                                return proc.returncode
                        deadline = max(started, row['sent']) + interval if row else None
                        if deadline is not None and time.monotonic() >= deadline:
                            with db:
                                record(db, task, worker, 'timeout', ref=f"m-{row['id']}")
                            break
                        try:
                            serve(server, db, child, proc.pid, deadline)
                        except (TimeoutError, ConnectionError):
                            pass
                finally:
                    stop_tree(proc)
            return 143
        finally:
            with db:
                db.execute('DELETE FROM active WHERE task=?', (task,))
                record(db, task, worker, 'end')


if __name__ == '__main__':
    mode, *args = sys.argv[1:]
    try:
        if mode == 'client':
            client(args)
        else:
            root = Path(args.pop(0))
            db = journal(root)
            if mode == 'watch':
                sys.exit(watch(db, root, *args[:3], args[3:]))
            with db:
                if mode == 'reset':
                    db.execute('DELETE FROM active')
                elif mode == 'parent':
                    print(command(db, json.load(sys.stdin)))
    except (ValueError, OSError, sqlite3.Error) as error:
        sys.exit(str(error))
