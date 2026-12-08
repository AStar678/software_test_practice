#!/usr/bin/env python3
"""潘多拉推送服务端（演示版，仅用 Python 标准库）。

职责很小：
  * 维护手机的 SSE 长连接（每台设备一条）
  * 接收管理端/命令行发来的消息，广播给在线设备
  * 每条消息落盘并带自增序号，手机上线后用 since 补齐关机/断网期间漏掉的
  * 提供一个网页，方便手动发消息

启动：python3 server.py --port 8099
发送：curl -X POST localhost:8099/api/v1/push/send \
        -H 'Content-Type: application/json' \
        -d '{"title":"潘多拉提醒","body":"今天还有 2 个任务未完成"}'
"""

import argparse
import html
import json
import os
import queue
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

SUBSCRIBERS = {}
BY_DEVICE = {}   # device -> active connection key, so a restart never double-delivers
LOCK = threading.Lock()
HISTORY_LIMIT = 500
TOKEN = ""

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
STORE_PATH = os.path.join(BASE_DIR, "messages.jsonl")

MESSAGES = []       # 最近 HISTORY_LIMIT 条，按 seq 升序
SEQ = [0]           # 单调自增，重启后从文件末尾恢复


def log(message):
    stamp = time.strftime("%H:%M:%S")
    print(f"[{stamp}] {message}", flush=True)


def load_store():
    if not os.path.exists(STORE_PATH):
        return
    try:
        with open(STORE_PATH, "r", encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    item = json.loads(line)
                except json.JSONDecodeError:
                    continue
                MESSAGES.append(item)
                SEQ[0] = max(SEQ[0], int(item.get("seq", 0)))
        del MESSAGES[:-HISTORY_LIMIT]
        log(f"已载入 {len(MESSAGES)} 条历史消息，最新序号 {SEQ[0]}")
    except OSError as error:
        log(f"读取消息存档失败：{error}")


def persist(item):
    try:
        with open(STORE_PATH, "a", encoding="utf-8") as handle:
            handle.write(json.dumps(item, ensure_ascii=False) + "\n")
    except OSError as error:
        log(f"写入消息存档失败：{error}")


def broadcast(title, body, level="normal", target=None):
    SEQ[0] += 1
    item = {
        "seq": SEQ[0],
        "id": uuid.uuid4().hex[:12],
        "title": title,
        "body": body,
        "level": level,
        "at": int(time.time() * 1000),
    }
    MESSAGES.append(item)
    del MESSAGES[:-HISTORY_LIMIT]
    persist(item)

    with LOCK:
        targets = [
            (key, sub) for key, sub in SUBSCRIBERS.items()
            if not target or target in (sub["device"], key)
        ]
    delivered = 0
    for _, sub in targets:
        try:
            sub["queue"].put_nowait(item)
            delivered += 1
        except Exception as error:  # noqa: BLE001 - a dead queue must not break the rest
            log(f"投递失败：{error}")
    return delivered, item


def backlog(since, target=None, limit=50):
    items = [item for item in MESSAGES if int(item.get("seq", 0)) > since]
    if target:
        items = [item for item in items if not item.get("to") or item.get("to") == target]
    return items[-limit:]


class Handler(BaseHTTPRequestHandler):
    server_version = "PandoraPush/1.0"

    def log_message(self, fmt, *args):  # keep the console readable
        return

    def authorized(self, query):
        if not TOKEN:
            return True
        if self.headers.get("X-Push-Token") == TOKEN:
            return True
        return query.get("token", [""])[0] == TOKEN

    def send_json(self, status, payload):
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(data)

    # ---------------------------------------------------------------- GET
    def do_GET(self):
        parsed = urlparse(self.path)
        path = parsed.path
        query = parse_qs(parsed.query)

        if path == "/":
            return self.page()
        if path in ("/api/v1/push/devices", "/devices"):
            return self.devices()
        if path == "/api/v1/push/stream":
            return self.stream(query)
        if path == "/api/v1/push/pending":
            if not self.authorized(query):
                return self.send_json(401, {"ok": False, "error": "token 不正确"})
            since = self.as_int(query, "since", 0)
            device = query.get("device", [""])[0] or None
            items = backlog(since, device)
            return self.send_json(200, {
                "ok": True,
                "items": items,
                "lastSeq": SEQ[0],
            })
        if path in ("/api/v1/push/send", "/send"):
            if not self.authorized(query):
                return self.send_json(401, {"ok": False, "error": "token 不正确"})
            title = query.get("title", ["潘多拉通知"])[0]
            body = query.get("body", [""])[0]
            level = query.get("level", ["normal"])[0]
            target = query.get("to", [""])[0] or None
            delivered, item = broadcast(title, body, level, target)
            log(f"发送「{title}」#{item['seq']} → {delivered} 台在线设备")
            return self.send_json(200, {"ok": True, "delivered": delivered, "message": item})
        return self.send_json(404, {"ok": False, "error": "未知路径"})

    # --------------------------------------------------------------- POST
    def do_POST(self):
        parsed = urlparse(self.path)
        if parsed.path not in ("/api/v1/push/send", "/send"):
            return self.send_json(404, {"ok": False, "error": "未知路径"})
        query = parse_qs(parsed.query)
        if not self.authorized(query):
            return self.send_json(401, {"ok": False, "error": "token 不正确"})
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length).decode("utf-8") if length else "{}"
        try:
            data = json.loads(raw or "{}")
        except json.JSONDecodeError:
            return self.send_json(400, {"ok": False, "error": "请求体不是合法 JSON"})
        title = (data.get("title") or "潘多拉通知").strip() or "潘多拉通知"
        body = data.get("body") or ""
        level = data.get("level") or "normal"
        target = data.get("to") or None
        delivered, item = broadcast(title, body, level, target)
        log(f"发送「{title}」#{item['seq']} → {delivered} 台在线设备")
        return self.send_json(200, {"ok": True, "delivered": delivered, "message": item})

    # ---------------------------------------------------------------- SSE
    def stream(self, query):
        if not self.authorized(query):
            return self.send_json(401, {"ok": False, "error": "token 不正确"})
        device = query.get("device", ["android"])[0] or "android"
        since = self.as_int(query, "since", 0)
        key = uuid.uuid4().hex[:8]
        channel = queue.Queue()

        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache, no-store")
        self.send_header("X-Accel-Buffering", "no")
        self.end_headers()

        pending = backlog(since, device)
        with LOCK:
            stale = BY_DEVICE.get(device)
            if stale and stale in SUBSCRIBERS:
                # The old socket may still be half-open after a process restart; retire it so
                # the same message is never pushed to the same device twice.
                try:
                    SUBSCRIBERS[stale]["queue"].put_nowait(None)
                except Exception:
                    pass
            SUBSCRIBERS[key] = {"device": device, "queue": channel, "since": time.time()}
            BY_DEVICE[device] = key
        log(f"设备上线：{device}（在线 {len(SUBSCRIBERS)}，补发 {len(pending)} 条）")

        try:
            self.wfile.write(b": connected\n\n")
            self.wfile.flush()
            for item in pending:
                self.write_event(item)
            while True:
                try:
                    item = channel.get(timeout=15)
                except queue.Empty:
                    self.wfile.write(b": keep-alive\n\n")
                    self.wfile.flush()
                    continue
                if item is None:
                    break
                self.write_event(item)
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass
        finally:
            with LOCK:
                SUBSCRIBERS.pop(key, None)
                if BY_DEVICE.get(device) == key:
                    BY_DEVICE.pop(device, None)
                online = len(SUBSCRIBERS)
            log(f"设备离线：{device}（在线 {online}）")

    def write_event(self, item):
        line = "event: push\ndata: " + json.dumps(item, ensure_ascii=False) + "\n\n"
        self.wfile.write(line.encode("utf-8"))
        self.wfile.flush()

    @staticmethod
    def as_int(query, name, default):
        try:
            return int(query.get(name, [str(default)])[0])
        except (TypeError, ValueError):
            return default

    # ------------------------------------------------------------- pages
    def devices(self):
        with LOCK:
            items = [
                {"id": key, "device": sub["device"],
                 "connectedFor": int(time.time() - sub["since"])}
                for key, sub in SUBSCRIBERS.items()
            ]
        return self.send_json(200, {"ok": True, "count": len(items), "devices": items})

    def page(self):
        with LOCK:
            devices = [sub["device"] for sub in SUBSCRIBERS.values()]
        recent = list(reversed(MESSAGES[-20:]))
        rows = "".join(
            f"<li>#{item['seq']} {html.escape(item['title'])}"
            f"<span class='muted'> {time.strftime('%H:%M:%S', time.localtime(item['at'] / 1000))}</span></li>"
            for item in recent
        ) or "<li class='muted'>还没有发送记录</li>"
        device_rows = "".join(f"<li>{html.escape(name)}</li>" for name in devices) \
            or "<li class='muted'>暂无在线设备</li>"
        body = PAGE.replace("{{DEVICES}}", device_rows) \
            .replace("{{HISTORY}}", rows) \
            .replace("{{COUNT}}", str(len(devices))) \
            .replace("{{SEQ}}", str(SEQ[0]))
        data = body.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


PAGE = """<!doctype html>
<html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>潘多拉推送</title>
<style>
 body{font-family:-apple-system,"PingFang SC",sans-serif;background:#f5f8f7;color:#193130;
      margin:0;padding:32px 20px;display:flex;justify-content:center}
 main{width:100%;max-width:560px}
 h1{font-size:24px;margin:0 0 4px}
 p.hint{color:#627674;font-size:14px;margin:0 0 22px}
 section{background:#fff;border-radius:14px;padding:18px;margin-bottom:16px;
         box-shadow:0 1px 3px rgba(25,49,48,.08)}
 h2{font-size:15px;margin:0 0 12px;color:#193130}
 label{display:block;font-size:13px;color:#627674;margin:10px 0 4px}
 input,textarea,select{width:100%;box-sizing:border-box;padding:10px 12px;border:1px solid #dde6e4;
       border-radius:8px;font-size:15px;font-family:inherit;background:#fafcfb}
 textarea{min-height:76px;resize:vertical}
 button{margin-top:14px;width:100%;padding:12px;border:0;border-radius:9px;background:#193130;
        color:#fff;font-size:15px}
 button:active{opacity:.85}
 ul{list-style:none;padding:0;margin:0;font-size:14px}
 li{padding:7px 0;border-bottom:1px solid #f0f4f3}
 li:last-child{border-bottom:0}
 .muted{color:#93a5a3}
 #tip{margin-top:10px;font-size:13px;color:#2f7d5c;min-height:18px}
</style>
<main>
 <h1>潘多拉推送</h1>
 <p class="hint">消息会存档，手机关机或断网期间发的，开机联网后自动补收。最新序号 #{{SEQ}}</p>

 <section>
   <h2>发送消息</h2>
   <label>标题</label>
   <input id="title" value="潘多拉提醒">
   <label>正文</label>
   <textarea id="body">今天还有 2 个任务未完成，记得看一下。</textarea>
   <label>级别</label>
   <select id="level"><option value="normal">普通</option><option value="high">重要</option></select>
   <button onclick="send()">发送推送</button>
   <div id="tip"></div>
 </section>

 <section>
   <h2>在线设备（{{COUNT}}）</h2>
   <ul>{{DEVICES}}</ul>
 </section>

 <section>
   <h2>最近发送</h2>
   <ul>{{HISTORY}}</ul>
 </section>
</main>
<script>
async function send(){
  const tip=document.getElementById('tip');
  tip.textContent='发送中…';
  try{
    const res=await fetch('/api/v1/push/send',{method:'POST',
      headers:{'Content-Type':'application/json'},
      body:JSON.stringify({title:document.getElementById('title').value,
        body:document.getElementById('body').value,
        level:document.getElementById('level').value})});
    const data=await res.json();
    tip.textContent=data.ok?('已送达 '+data.delivered+' 台在线设备，消息已存档'):('失败：'+data.error);
    if(data.ok) setTimeout(()=>location.reload(),800);
  }catch(e){tip.textContent='请求失败：'+e.message;}
}
</script>
</html>"""


def main():
    global TOKEN
    parser = argparse.ArgumentParser(description="潘多拉推送服务端")
    parser.add_argument("--port", type=int, default=8099)
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--token", default="", help="可选，设置后设备与发送方都要带同一令牌")
    args = parser.parse_args()
    TOKEN = args.token
    load_store()

    server = ThreadingHTTPServer((args.host, args.port), Handler)
    server.daemon_threads = True
    log(f"潘多拉推送服务已启动：http://127.0.0.1:{args.port}"
        + ("（已启用令牌）" if TOKEN else "（未启用令牌）"))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        log("已停止")


if __name__ == "__main__":
    main()
