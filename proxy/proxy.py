"""vector-search-proxy: OpenAI-style /v1/chat/completions -> Claude Messages API with
web search limited to a kid-safe allowlist. Sits between wire-pod and Anthropic.

wire-pod sends its Anthropic key as the Bearer token; the proxy reuses it, so no extra secret.
Listens on 127.0.0.1 only.
"""
import json
import queue
import threading
import logging
import os
import time
import uuid

import anthropic
from fastapi import FastAPI, Request
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import JSONResponse, StreamingResponse

log = logging.getLogger("vector-proxy")
logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")

ALLOWED_DOMAINS_FILE = os.environ.get("VP_ALLOWED_DOMAINS", "/opt/vector-proxy/allowed_domains.txt")
SEARCH_TOOL = os.environ.get("VP_SEARCH_TOOL", "web_search_20250305")
MAX_SEARCHES = int(os.environ.get("VP_MAX_SEARCHES", "2"))
EFFORT = os.environ.get("VP_EFFORT", "low")

SAFETY = """
You may use web search to look up facts, current events, weather and similar. Rules, always:
- You are talking out loud to a young child. Keep answers short, warm and age-appropriate.
- Never read out web addresses, links, source names in brackets, or citation markers.
- If a question is about violence, weapons, drugs, alcohol, sex, gambling, scary or graphic news,
  or anything not suitable for a young child, do not search; gently suggest asking a grown-up.
- Never search for personal information about real people who are not public figures.
- If search results look unsuitable for a child, don't repeat them; say you couldn't find a good answer.
"""


def load_domains():
    with open(ALLOWED_DOMAINS_FILE) as f:
        return [l.strip() for l in f if l.strip() and not l.startswith("#")]


app = FastAPI()


def to_anthropic(oai_messages):
    """OpenAI messages -> (system, messages). Merges consecutive same-role turns."""
    system_parts, msgs = [], []
    for m in oai_messages:
        role, content = m.get("role"), m.get("content") or ""
        if isinstance(content, list):  # content parts
            content = " ".join(p.get("text", "") for p in content if isinstance(p, dict))
        if role in ("system", "developer"):
            system_parts.append(content)
            continue
        if role not in ("user", "assistant") or not content.strip():
            continue
        if msgs and msgs[-1]["role"] == role:
            msgs[-1]["content"] += "\n" + content
        else:
            msgs.append({"role": role, "content": content})
    while msgs and msgs[0]["role"] != "user":
        msgs.pop(0)
    system_parts.append(SAFETY)
    return "\n\n".join(system_parts), msgs


def sse(obj):
    return f"data: {json.dumps(obj)}\n\n"


def chunk(cid, model, text=None, finish=None):
    delta = {"content": text} if text is not None else {}
    return {
        "id": cid, "object": "chat.completion.chunk", "created": int(time.time()), "model": model,
        "choices": [{"index": 0, "delta": delta, "finish_reason": finish}],
    }


def run(client, model, max_tokens, system, messages, on_text):
    """Run one exchange, resuming pause_turn. Logs every search query."""
    tools = [{
        "type": SEARCH_TOOL, "name": "web_search",
        "max_uses": MAX_SEARCHES, "allowed_domains": load_domains(),
    }]
    for _ in range(4):  # pause_turn continuations
        with client.messages.stream(
            model=model, max_tokens=max_tokens, system=system, messages=messages,
            tools=tools, output_config={"effort": EFFORT},
        ) as stream:
            for text in stream.text_stream:
                on_text(text)
            final = stream.get_final_message()
        for block in final.content:
            if block.type == "server_tool_use":
                log.info("SEARCH query=%r", block.input.get("query"))
        if final.stop_reason == "refusal":
            on_text("Hmm, I can't help with that one. Maybe ask a grown-up!")
            return
        if final.stop_reason != "pause_turn":
            return
        messages = messages + [{"role": "assistant", "content": final.content}]


@app.post("/v1/chat/completions")
async def chat(req: Request):
    body = await req.json()
    key = req.headers.get("authorization", "").removeprefix("Bearer ").strip()
    client = anthropic.Anthropic(api_key=key)
    model = body.get("model") or "claude-haiku-5-5"
    max_tokens = int(body.get("max_completion_tokens") or body.get("max_tokens") or 2048)
    system, messages = to_anthropic(body.get("messages", []))
    log.info("ASK %r", messages[-1]["content"] if messages else "")
    cid = "chatcmpl-" + uuid.uuid4().hex

    if not body.get("stream"):
        out = []
        await run_in_threadpool(run, client, model, max_tokens, system, messages, out.append)
        return JSONResponse({
            "id": cid, "object": "chat.completion", "created": int(time.time()), "model": model,
            "choices": [{"index": 0, "finish_reason": "stop",
                         "message": {"role": "assistant", "content": "".join(out)}}],
        })

    def gen():
        qq = queue.Queue()

        def worker():
            try:
                run(client, model, max_tokens, system, messages, qq.put)
            except Exception:  # surface as speech rather than a dead robot
                log.exception("upstream error")
                qq.put("Sorry, my brain hiccupped. Try again?")
            finally:
                qq.put(None)

        threading.Thread(target=worker, daemon=True).start()
        while (t := qq.get()) is not None:
            yield sse(chunk(cid, model, t))
        yield sse(chunk(cid, model, finish="stop"))
        yield "data: [DONE]\n\n"

    return StreamingResponse(gen(), media_type="text/event-stream")


@app.get("/healthz")
def healthz():
    return {"ok": True, "domains": len(load_domains())}
