#!/usr/bin/env bash
# Seeds a local account that looks like real use, for the App Store
# screenshots: three weeks of check-ins, sleep, water and runs, fourteen weeks
# of strength sessions with every set logged, goals part-way done, a training
# plan with a session today, a coach conversation that draws on what it
# remembers, and four friends with a feed of their runs, goals and streaks and
# a crew on a check-in challenge. Everyone in it is invented. The coach's
# words are written directly because the local fake model's replies would not
# show what the coach does. Local database only.
#
#   eval "$(scripts/seed-screenshots.sh)"   # exports TEST_RUNNER_SHOTS_*
#
# SHOTS_API      the local API, http://localhost:8090 by default
# SHOTS_PG       the Postgres container; north-client's compose one by default
# SHOTS_DB       the database in it, north by default
# SHOTS_LONG_CHAT set for iPad shots: a longer coach conversation
# SHOTS_PASSWORD the demo account's password; made up afresh when unset
set -euo pipefail
export SHOTS_API="${SHOTS_API:-http://localhost:8090}" SHOTS_PG="${SHOTS_PG:-north-client-postgres-1}" SHOTS_DB="${SHOTS_DB:-north}"
case "$SHOTS_API" in http://localhost:*|http://127.0.0.1:*) ;; *) echo "SHOTS_API must be local" >&2; exit 1 ;; esac
python3 - <<'PY'
import datetime as dt, json, os, random, secrets, subprocess, sys, time, urllib.request, uuid, zlib
base = os.environ["SHOTS_API"].rstrip("/") + "/api/v1"
random.seed(7)

def call(method, path, token=None, body=None):
    req = urllib.request.Request(base + path, method=method, data=json.dumps(body or {}).encode(),
                                 headers={"Content-Type": "application/json", **({"Authorization": "Bearer " + token} if token else {})})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            raw = r.read().decode()
            return json.loads(raw) if raw.strip()[:1] in ("{", "[") else raw
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {path}: {e.code} {e.read().decode()[:400]}")

def q(s):
    return "'" + s.replace("'", "''") + "'"

def psql(rows):
    proc = subprocess.run(["docker", "exec", "-i", os.environ["SHOTS_PG"], "psql", "-U", "north", "-d", os.environ["SHOTS_DB"], "-v", "ON_ERROR_STOP=1"],
                          input="begin;\n" + "\n".join(rows) + "\ncommit;\n", text=True, capture_output=True)
    if proc.returncode:
        sys.exit(proc.stderr[-600:])

email, password = f"shots+{int(time.time())}@example.com", os.environ.get("SHOTS_PASSWORD") or "Aa1-" + secrets.token_urlsafe(12)
today = dt.date.today()
token = call("POST", "/auth/signup", body={"email": email, "password": password, "passwordConfirmation": password,
                                           "displayName": "Alex", "timezone": "Europe/Lisbon"})["token"]
call("POST", "/onboarding", token, {"focusAreas": ["fitness", "sleep", "habits"], "coachingStyle": "supportive",
                                    "nearTermGoal": "Run a 10k under an hour"})
user = call("GET", "/me", token)["user"]["id"]
call("PUT", "/ai-consent", token, {"decision": "granted"})

def goal(title, motivation, success, category, target, milestones, done):
    g = call("POST", "/goals", token, {"title": title, "motivation": motivation, "success": success,
                                       "category": category, "targetDate": target})
    for i, m in enumerate(milestones):
        ms = call("POST", f"/goals/{g['id']}/milestones", token, {"title": m})
        mid = ms.get("id") or ms.get("milestone", {}).get("id") or (ms.get("milestones") or [{}])[-1].get("id")
        if i < done and mid:
            call("PUT", f"/goals/{g['id']}/milestones/{mid}/status", token, {"status": "completed"})
    kept.append(g["id"])
    return g

kept = []
run = goal("Run a 10k under an hour", "Feel fit again after a slow year", "A timed 10k at 59:59 or better",
           "fitness", str(today + dt.timedelta(weeks=8)), ["Run 5k without stopping", "Three runs a week for a month", "Run 10k at any pace", "10k under an hour"], 2)
goal("Sleep seven hours on weeknights", "Mornings are easier rested", "Four weeks averaging 7 h",
     "health", str(today + dt.timedelta(weeks=5)), ["Lights out by 23:00", "No phone in bed for two weeks", "Four-week average of 7 h"], 1)
goal("Read twelve books in a year", "Less scrolling, more reading", "Twelve finished books",
     "learning", str(today + dt.timedelta(weeks=20)), ["Four books", "Eight books", "Twelve books"], 2)

rows = []
for note, age in [("Three runs a week for four weeks now.", "12 days"), ("Long run is up to 9k.", "2 days")]:
    note_id = call("POST", f"/goals/{run['id']}/updates", token, {"note": note})["id"]
    rows.append(f"update goal_updates set created_at = now() - interval '{age}' where id = '{note_id}';")

# Friends, their feed and a crew. Everyone follows everyone through invite
# links and shares every category; feed items come from the real API calls
# that record them, then their times are spread out below.
now = dt.datetime.now(dt.timezone.utc)
psql(["update users set handle = null where email like 'shots+%' and id <> " + q(user) + ";"])  # handles are unique; free earlier runs'
sharing ={"training": True, "streaks": True, "goals": True}
call("PUT", "/social/handle", token, {"handle": "alex_k"})
call("PUT", "/social/sharing", token, sharing)
friends = {}
for name, handle in [("Leo", "leo_runs"), ("Zoe", "zoe_moves"), ("Ana", "ana_swims"), ("Sam", "sam_lifts")]:
    t = call("POST", "/auth/signup", body={"email": f"shots+{handle}+{int(time.time())}@example.com", "password": password,
                                         "passwordConfirmation": password, "displayName": name, "timezone": "Europe/Lisbon"})["token"]
    call("PUT", "/social/handle", t, {"handle": handle})
    call("PUT", "/social/sharing", t, sharing)
    friends[name] = {"token": t, "id": call("GET", "/me", t)["user"]["id"]}
tokens = [token] + [f["token"] for f in friends.values()]
codes = [call("GET", "/invites", t)["code"] for t in tokens]
for t in tokens:
    for c in codes:
        call("POST", f"/invites/{c}/redeem", t)

# This week's earlier check-ins fill the crew challenge; Sam's six days make
# today's check-in his seventh, which records the streak.
monday = today - dt.timedelta(days=today.weekday())
earlier = {"Leo": [monday + dt.timedelta(days=i) for i in range(today.weekday())][-2:],
           "Zoe": [today - dt.timedelta(days=1)] if today > monday else [],
           "Sam": [today - dt.timedelta(days=d) for d in range(6, 0, -1)]}
psql([f"insert into check_ins (user_id, local_date, mood, energy, wins) values ('{friends[n]['id']}', '{day}', 4, 4, 'Showed up') on conflict do nothing;"
      for n, days in earlier.items() for day in days])
for name, wins_today in [("Leo", "Morning run, felt easy"), ("Zoe", "Strength before work"), ("Sam", "Seven days in a row")]:
    call("PUT", "/check-ins/today", friends[name]["token"], {"mood": 4, "energy": 4, "wins": wins_today})

for name, code, minutes, km, ago in [("Leo", "running_9_8kmh", 38, 6.2, 98), ("Zoe", "yoga", 45, None, 225), ("Ana", "hiking", 95, 7.4, 1750),
                                       ("Sam", "strength_training", 55, None, 1290), ("Leo", "running_9_8kmh", 31, 5.0, 2980), ("Zoe", "strength_training", 50, None, 3150)]:
    t = friends[name]["token"]
    call("PUT", "/calculator/biometrics", t, {"weightKg": 64, "heightCm": 170, "dateOfBirth": "1992-03-14", "sex": "female" if name in ("Zoe", "Ana") else "male"})
    call("POST", "/activity/log", t, {"activityCode": code, "durationMinutes": minutes, "distanceKm": km,
                                      "startedAt": (now - dt.timedelta(minutes=ago)).isoformat()})

zoe = friends["Zoe"]["token"]
half = call("POST", "/goals", zoe, {"title": "Run a half marathon", "motivation": "Prove I can", "success": "Cross the line",
                                     "category": "fitness", "targetDate": str(today + dt.timedelta(weeks=2))})
call("PUT", f"/goals/{half['id']}/status", zoe, {"status": "achieved"})
ana = friends["Ana"]["token"]
swim = call("POST", "/goals", ana, {"title": "Learn front crawl", "motivation": "Swim with my kids", "success": "400 m without stopping",
                                     "category": "fitness", "targetDate": str(today + dt.timedelta(weeks=12))})
ms = call("POST", f"/goals/{swim['id']}/milestones", ana, {"title": "Swim 100 m without stopping"})
mid = ms.get("id") or ms.get("milestone", {}).get("id") or (ms.get("milestones") or [{}])[-1].get("id")
call("PUT", f"/goals/{swim['id']}/milestones/{mid}/status", ana, {"status": "completed"})

# Alex has kudos to give and to take back; the others cheer most moments.
for giver, t in [("Alex", token)] + [(n, f["token"]) for n, f in friends.items()]:
    for item in call("GET", "/feed", t)["items"]:
        if item["mine"]:
            continue
        # Nobody cheers everything, so the counts differ.
        if giver != "Alex" and zlib.crc32(f"{giver}{item['title']}".encode()) % 5 < 2:
            continue
        if giver == "Alex" and item["kind"] == "streak_reached":
            continue
        if giver != "Alex" and item["displayName"] == "Alex" and giver not in ("Leo", "Zoe"):
            continue
        call("POST", f"/achievements/{item['id']}/kudos", t)

for owner, kind, age in [(friends["Sam"]["id"], "streak_reached", "35 minutes"), (friends["Sam"]["id"], "badge_earned", "35 minutes"), (friends["Zoe"]["id"], "badge_earned", "5 hours"), (friends["Ana"]["id"], "badge_earned", "1 day 2 hours"), (friends["Zoe"]["id"], "goal_completed", "5 hours"),
                         (friends["Ana"]["id"], "milestone_reached", "1 day 2 hours")]:
    rows.append(f"update achievements set occurred_at = now() - interval '{age}' where user_id = '{owner}' and kind = '{kind}';")
# The first-time badges all came in the same minute, which nobody's feed does.
rows.append("delete from achievements where kind = 'badge_earned' and title in ('First Follower', 'First Workout');")
# One of Alex's own moments is enough; the feed is about the friends.
rows.append(f"delete from achievements where user_id = '{user}' and title <> 'Reached a milestone: Run 5k without stopping';")
rows.append(f"update achievements set occurred_at = now() - interval '2 days' where user_id = '{user}';")

crew = call("POST", "/crews", token, {"name": "Morning runners"})
crew_code = crew["joinUrl"].rstrip("/").rsplit("/", 1)[-1]
for f in friends.values():
    call("POST", f"/crews/join/{crew_code}", f["token"])
call("PUT", f"/crews/{crew['id']}/challenge", token, {"kind": "checkins", "target": 5})
wins = ["Easy 5k before work", "Stretched after the run", "In bed by eleven", "Strength session done",
        "Walked at lunch", "Long run felt good", "Drank my water", "Read 30 pages"]
last_sunday = today - dt.timedelta(days=(today.weekday() + 1) % 7 or 7)
for d in range(20, -1, -1):
    day = today - dt.timedelta(days=d)
    mood, energy = random.choice([3, 4, 4, 5]), random.choice([3, 3, 4, 4, 5])
    rows.append(f"insert into check_ins (user_id, local_date, mood, energy, wins) values ('{user}', '{day}', {mood}, {energy}, {q(random.choice(wins))}) on conflict do nothing;")
    rows.append(f"insert into sleep_logs (user_id, local_date, duration_minutes, quality) values ('{user}', '{day}', {455 if d == 0 else random.choice([395, 410, 425, 440, 455, 470])}, {random.choice([3, 4, 4, 5])}) on conflict do nothing;")
    for ml in random.sample([250, 330, 500, 500, 250], 4):
        rows.append(f"insert into hydration_logs (user_id, log_date, amount_ml, logged_at) values ('{user}', '{day}', {ml}, '{day} 10:00+01');")
    # Runs on the days the plan leaves free; the last Sunday was the long one.
    if (day.weekday() - today.weekday()) % 7 in (1, 3, 5) and d:
        kind, minutes, dist = ("running_9_8kmh", 61, 9000) if day == last_sunday else random.choice([("running_9_8kmh", 33, 5000), ("running_9_8kmh", 38, 6200)])
        start = dt.datetime.combine(day, dt.time(7, 15))
        end = start + dt.timedelta(minutes=minutes)
        rows.append("insert into activity_sessions (user_id, activity_code, source, status, weight_kg_snapshot, started_at, ended_at, total_paused_seconds, calories_burned, distance_m, created_at, updated_at) "
                    f"values ('{user}', '{kind}', 'manual', 'completed', 72, '{start}+01', '{end}+01', 0, {minutes * 9}, {dist or 'null'}, now(), now());")

# Today's My Day cards: an early run, meals so far, coffee, supplements,
# screen time, and the daylight and stand hours a watch would report.
rows.append("insert into activity_sessions (user_id, activity_code, source, status, weight_kg_snapshot, started_at, ended_at, total_paused_seconds, calories_burned, distance_m, created_at, updated_at) "
            f"values ('{user}', 'running_9_8kmh', 'manual', 'completed', 72, '{today} 07:00+01', '{today} 07:38+01', 0, 430, 6200, now(), now());")
# A macro target, so the Food card's rings have something to fill.
call("PUT", "/calculator/biometrics", token, {"weightKg": 72, "heightCm": 176, "dateOfBirth": "1991-05-14", "sex": "male"})
call("POST", "/calculator/plan", token, {"activityLevel": "moderate", "goal": "maintenance", "macroSplit": "moderate_carb"})
for label, kcal, p, f, c, at in [("Oats, banana and peanut butter", 520, 18, 16, 74, "08:10"),
                                 ("Chicken, rice and greens", 640, 46, 14, 78, "13:05"),
                                 ("Greek yoghurt and berries", 210, 17, 4, 26, "16:30")]:
    rows.append(f"insert into food_logs (user_id, log_date, label, calories, protein_g, fat_g, carbs_g, logged_at) values ('{user}', '{today}', {q(label)}, {kcal}, {p}, {f}, {c}, '{today} {at}+01');")
rows.append(f"insert into caffeine_logs (user_id, log_date, mg, label, logged_at) values ('{user}', '{today}', 95, 'Coffee', '{today} 08:15+01'), ('{user}', '{today}', 65, 'Espresso', '{today} 13:30+01');")
rows.append(f"insert into supplement_logs (user_id, log_date, name, nutrients, logged_at) values ('{user}', '{today}', 'Multivitamin', '{{vitamin_a,vitamin_b12,vitamin_c,vitamin_d,vitamin_e,zinc,iodine,folate}}', '{today} 08:20+01'), ('{user}', '{today}', 'Omega-3', '{{omega3}}', '{today} 08:20+01'), ('{user}', '{today}', 'Magnesium', '{{magnesium}}', '{today} 08:20+01');")
rows.append(f"insert into screen_time_logs (user_id, local_date, minutes) values ('{user}', '{today}', 118) on conflict do nothing;")
rows.append(f"insert into health_metrics (user_id, source, metric, value, unit, started_at) values ('{user}', 'apple_health', 'time_in_daylight', 48, 'min', '{today} 09:00+01'), ('{user}', 'apple_health', 'stand_hours', 9, 'h', '{today} 08:00+01') on conflict do nothing;")

# The plan: three strength days, one of them today, and fourteen weeks of it
# done with every set logged, which is what Training Stats draws.
def ex(name, slug, sets, reps, rest, equipment, primary, secondary, cue):
    return {"name": name, "catalog_slug": slug, "illustration_slug": slug, "sets": sets, "reps": reps, "rest_seconds": rest,
            "equipment": equipment, "form_cues": cue, "substitute": "", "primary_muscles": primary,
            "secondary_muscles": secondary, "stabilizer_muscles": []}
squat = ex("Barbell Full Squat", "barbell-full-squat", 4, "6-8", 150, "barbell", ["quads"], ["glutes", "hamstrings", "erectors", "abs"], "Brace, then sit between your hips.")
bridge = ex("Glute Bridge", "glute-bridge", 3, "12", 60, "none", ["glutes"], [], "Squeeze at the top.")
lunge = ex("Forward Lunge", "forward-lunge", 3, "10 each", 90, "none", ["quads"], ["glutes", "hamstrings", "abs"], "Long step, upright torso.")
bug = ex("Dead Bug", "dead-bug", 3, "10", 60, "none", ["abs"], ["quads"], "Low back stays down.")
press = ex("Dumbbell Bench Press", "dumbbell-bench-press", 4, "8-10", 120, "dumbbell", ["chest"], ["triceps", "delts"], "Shoulder blades pinned.")
row = ex("Barbell Row", "barbell-row", 4, "8-10", 120, "barbell", ["lats"], ["biceps", "delts"], "Pull to the lower ribs.")
push = ex("Push-up", "push-up", 3, "12", 90, "none", ["chest"], ["triceps", "delts", "abs"], "Body in one line.")
order = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
split = {(today.weekday() + n) % 7: day for n, day in
         [(0, ("Lower body", [squat, lunge, bridge, bug])), (2, ("Upper body", [press, row, push])), (4, ("Full body", [squat, press, row, bridge]))]}
plan = {"name": "Strength and 10k", "weeks_total": 16,
        "rationale": "Three strength days, with your runs on the days between them.",
        "days": [{"weekday": order[i], "focus": split[i][0], "exercises": split[i][1], "start_time": "18:00"} for i in sorted(split)]}
WEEKS = 14
began = monday - dt.timedelta(weeks=WEEKS)
intake, plan_id = str(uuid.uuid4()), str(uuid.uuid4())
rows.append("insert into workout_intakes (id, user_id, goal, experience, days_per_week, session_minutes, equipment, limitations, created_at) "
            f"values ('{intake}', '{user}', 'Run a 10k and build strength', 'intermediate', 3, 50, array['barbell', 'dumbbell'], '', '{began} 06:00+00');")
rows.append("insert into workout_plans (id, user_id, intake_id, name, plan, model, provider, created_at, source) "
            f"values ('{plan_id}', '{user}', '{intake}', '{plan['name']}', $j${json.dumps(plan)}$j$, 'seed', 'seed', '{began} 06:00+00', 'ai');")
rows.append(f"insert into workout_active_plans (user_id, intake_id) values ('{user}', '{intake}') on conflict (user_id) do update set intake_id = excluded.intake_id;")

# Starting weight, gain a week and reps of each loaded lift. The press levels
# off, because a real one does.
loads = {squat["catalog_slug"]: (70, 1.2, 7), press["catalog_slug"]: (18, 0.5, 9), row["catalog_slug"]: (42.5, 0.9, 9)}
missed = {(10, 4), (6, 2), (3, 4)}  # (weeks ago, days after today's weekday)
for w in range(WEEKS, -1, -1):
    for i in sorted(split):
        day = monday - dt.timedelta(weeks=w) + dt.timedelta(days=i)
        if day >= today or (w, (i - today.weekday()) % 7) in missed:
            continue
        focus, exercises = split[i]
        session, start = str(uuid.uuid4()), f"{day} 18:00+00"
        rows.append("insert into activity_sessions (id, user_id, activity_code, source, status, weight_kg_snapshot, started_at, ended_at, total_paused_seconds, calories_burned, plan_weekday, created_at, updated_at) "
                    f"values ('{session}', '{user}', 'strength_training', 'manual', 'completed', 72, '{start}', '{day} 18:52+00', 0, 310, '{order[i]}', now(), now());")
        minute = 2
        for e in exercises:
            slug = e["catalog_slug"]
            base_kg, gain, reps = loads.get(slug, (0, 0, 10))
            step = min(WEEKS - w, 8) if slug == press["catalog_slug"] else WEEKS - w
            unit = 2.5 if e["equipment"] == "barbell" else 1
            # A lighter Full body day, and the odd day that goes less well.
            kg = round((base_kg + gain * step - (unit if base_kg and focus == "Full body" and random.random() < 0.5 else 0)) / unit) * unit
            sets = e["sets"] - (1 if random.random() < 0.12 else 0)
            for n in range(1, sets + 1):
                rows.append("insert into set_logs (user_id, activity_session_id, log_date, exercise_slug, exercise_name, set_number, weight_kg, reps, performed_at, kind, rir) "
                            f"values ('{user}', '{session}', '{day}', '{slug}', {q(e['name'])}, {n}, {kg}, {reps + (1 if n == 1 else 0)}, '{day} 18:{minute:02d}+00', 'work', 2);")
                minute = min(minute + 3, 51)

conv = str(uuid.uuid4())
rows.append(f"insert into conversations (id, user_id, title, kind, created_at, updated_at) values ('{conv}', '{user}', 'Legs after the long run', 'chat', now() - interval '20 minutes', now());")
upper_day, full_day = order[(today.weekday() + 2) % 7], order[(today.weekday() + 4) % 7]
noticed = (today.replace(day=1) - dt.timedelta(days=40)).strftime("%B")
chat = [
    ("user", "Did the long run on Sunday. 9k, slower than planned but I finished it."),
    ("model", "9k is your longest run so far, well done. Slower is fine on a long run; the point is time on your feet. How do your legs feel?"),
    ("user", "Still heavy. Should I do lower body today?"),
    ("model", f"You told me in {noticed} that heavy legs after a long run usually ease once you've warmed up, so start with the warm-up and see.\n\n"
              f"If they still feel heavy, do three sets of squats instead of four and skip the lunges. {upper_day} is upper body, so your legs get a break before {full_day}."),
    ("user", "Good plan. I'll start light."),
    ("model", "Sounds right. You're on track for the 10k: two of four milestones done, eight weeks to go."),
]
# An iPad screen has room for a longer talk, which a phone would scroll.
if os.environ.get("SHOTS_LONG_CHAT"):
    easy, steady, long = (order[(today.weekday() + n) % 7] for n in (1, 3, 5))
    chat += [
        ("user", "What weight should I start the squats at?"),
        ("model", "Your last sets were 85 kg with about two reps left in each. If your legs feel fine after the warm-up, stay at 85 kg until every set reaches eight reps, then add 2.5 kg."),
        ("user", "And how was last week overall?"),
        ("model", f"All three strength sessions done, three runs, and a check-in every day. Your shoulders were the one muscle group under plan, so keep all three sets of push-ups on {upper_day}."),
        ("user", "Will do. When should I run again?"),
        ("model", f"{easy}, something easy. Make {steady} a steady 5k and keep {long} for the long run."),
        ("user", "What's left before the 10k?"),
        ("model", "Two milestones. First a 10k at any pace, which is only 1k more than your last long run. Then the timed one, under an hour."),
    ]
for i, (role, text) in enumerate(chat):
    rows.append(f"insert into messages (conversation_id, role, content, created_at) values ('{conv}', '{role}', {q(text)}, now() - interval '{(len(chat) - i) * 3} minutes');")
for cat, text in [("health", "Legs feel heavy after a long run, then ease once warmed up."),
                  ("preference", "Prefers strength sessions after work."),
                  ("goal", "Training for a 10k under an hour.")]:
    rows.append(f"insert into user_memories (user_id, category, content, status, source, created_at, updated_at) values ('{user}', '{cat}', {q(text)}, 'approved', 'extraction', now() - interval '70 days', now());")

# Onboarding opens its own goal and a first coach thread; the shots show only
# the seeded ones.
rows.append(f"delete from conversations where user_id = '{user}' and id <> '{conv}';")
rows.append(f"delete from goals where user_id = '{user}' and id not in ({', '.join(q(k) for k in kept)});")
rows.append(f"update users set created_at = '{began} 05:00+00' where id = '{user}';")
rows.append(f"update check_ins set created_at = local_date + time '07:05', updated_at = local_date + time '07:05' where user_id = '{user}';")
psql(rows)
# Reading Today settles the month's challenge; date it like the rest.
call("GET", "/today", token), call("GET", "/overview", token), call("GET", "/awards", token)
psql([f"update achievements set occurred_at = now() - interval '4 days' where user_id = '{user}' and kind = 'monthly_challenge_met';"])
# Badges earned by the seeding would open as celebrations over the first shot.
for award in (call("GET", "/awards/unseen", token) or {}).get("awards", []):
    call("POST", f"/awards/{award['id']}/seen", token)
print(f"export TEST_RUNNER_SHOTS_EMAIL='{email}' TEST_RUNNER_SHOTS_PASSWORD='{password}' TEST_RUNNER_SHOTS_CREW='Morning runners'")
PY
