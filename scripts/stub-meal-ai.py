#!/usr/bin/env python3
"""A stand-in for Anthropic's Messages API: every photo is one salmon bowl, and a
missed session goes to Sunday.

For MealScanUITests, ProgressCheckUITests and PlanUITests: the server's own
fake model never calls tools. Nothing
leaves this machine and no key is used. Run the local server against it:

    python3 scripts/stub-meal-ai.py &
    ANTHROPIC_BASE_URL=http://127.0.0.1:9911 ANTHROPIC_API_KEY=stub \\
      ANTHROPIC_FIRST=true AI_PROVIDER_CHAIN=fake <run the server on 8090>

A request with a response schema gets the plate as JSON (Scan Meal), or for a
progress check (PROGRESS_BODY_FAT_PHOTOS=true on the server) a body fat range.
Two photos or more are refused, so both answers can be tested. A chat
message with the word "plate" in it gets a log_meal_estimate call. "I missed X
this week", which Rebalance with Coach writes, gets a move_training_session call
from yesterday to Sunday. Anything else gets a sentence.
"""
import datetime
import json
import re
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PLATE = {
    "name": "Salmon bowl", "confidence": "medium", "notes": "The amount of oil is a guess.",
    "items": [
        {"name": "Salmon", "grams": 140, "protein_g": 29, "carb_g": 0, "fat_g": 19, "alcohol_g": 0},
        {"name": "Rice, cooked", "grams": 180, "protein_g": 5, "carb_g": 51, "fat_g": 0.5, "alcohol_g": 0},
        {"name": "Oil, added", "grams": 8, "protein_g": 0, "carb_g": 0, "fat_g": 8, "alcohol_g": 0},
    ],
}

BODY = {
    "quality_status": "usable", "rejection_reasons": [], "retake_tips": [], "lighting_bias": "neutral",
    "visual_cues": ["Waist outline visible from the front."], "uncertainty_factors": ["One photo only."],
    "bf_low_pct": 18, "bf_high_pct": 22, "confidence": "moderate",
}
BODY_REFUSED = {
    **BODY, "quality_status": "rejected", "rejection_reasons": ["loose_clothing"],
    "retake_tips": ["Wear something fitted."], "visual_cues": [], "uncertainty_factors": [],
    "bf_low_pct": 0, "bf_high_pct": 0, "confidence": "low",
}


def last_said(messages):
    """What the last message says, or nothing when it carries tool results."""
    content = messages[-1]["content"]
    if isinstance(content, str):
        return content
    return " ".join(block.get("text", "") for block in content if block["type"] == "text")


def answer(body):
    wanted = (body.get("output_config") or {}).get("format")
    if wanted and "quality_status" in json.dumps(wanted):
        photos = sum(block["type"] == "image" for m in body["messages"] for block in m["content"] if isinstance(block, dict))
        return [{"type": "text", "text": json.dumps(BODY if photos < 2 else BODY_REFUSED)}]
    if wanted:
        return [{"type": "text", "text": json.dumps({"kind": "meal", **PLATE})}]
    tools = {tool["name"] for tool in body.get("tools") or []}
    if "log_meal_estimate" in tools and "plate" in last_said(body["messages"]).lower():
        return [{"type": "text", "text": "That looks like a salmon bowl with rice."},
                {"type": "tool_use", "id": "toolu_stub", "name": "log_meal_estimate", "input": PLATE}]
    missed = re.search(r"I missed (.+?) this week", last_said(body["messages"]))
    if "move_training_session" in tools and missed:
        yesterday = datetime.date.today() - datetime.timedelta(days=1)
        return [{"type": "text", "text": "Sunday is free, so it fits there."},
                {"type": "tool_use", "id": "toolu_move", "name": "move_training_session",
                 "input": {"session": missed.group(1), "from": yesterday.strftime("%A"), "to": "Sunday"}}]
    return [{"type": "text", "text": "This is the stub model."}]


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        blocks = answer(body)
        stop = "tool_use" if blocks[-1]["type"] == "tool_use" else "end_turn"
        message = {"id": "msg_stub", "type": "message", "role": "assistant", "model": body["model"],
                   "content": [], "stop_reason": None, "stop_sequence": None,
                   "usage": {"input_tokens": 1, "output_tokens": 1}}
        self.send_response(200)
        if not body.get("stream"):
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps({**message, "content": blocks, "stop_reason": stop}).encode())
            return
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        self.event("message_start", message=message)
        for index, block in enumerate(blocks):
            if block["type"] == "text":
                start, delta = {"type": "text", "text": ""}, {"type": "text_delta", "text": block["text"]}
            else:
                start = {**block, "input": {}}
                delta = {"type": "input_json_delta", "partial_json": json.dumps(block["input"])}
            self.event("content_block_start", index=index, content_block=start)
            self.event("content_block_delta", index=index, delta=delta)
            self.event("content_block_stop", index=index)
        self.event("message_delta", delta={"stop_reason": stop, "stop_sequence": None}, usage={"output_tokens": 1})
        self.event("message_stop")

    def event(self, name, **data):
        self.wfile.write(f"event: {name}\ndata: {json.dumps({'type': name, **data})}\n\n".encode())
        self.wfile.flush()

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 9911), Handler).serve_forever()
