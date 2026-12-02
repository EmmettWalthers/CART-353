# RUNWAY
### A 90-Second Air Traffic Control Game

**Student project · Godot · Terminal / pixel UI**

---

## 1. Elevator pitch

**RUNWAY** is a high-pressure airport arrival board. You manage a single runway for 90 seconds. Planes arrive with limited **fuel** and impatient **passengers**. One crash ends the shift.

You are not just clicking LAND — you are choosing what to sacrifice.

---

## 2. The fantasy

| Aesthetic | Why it fits |
|---|---|
| Black & white console | Feels like a radar / ops terminal |
| Pixel font + icons | Readable under stress, cohesive pack |
| Split-flap “RUNWAY” logo | Airport identity without clutter |
| Inverted blink warnings | Crisis reads instantly |

The UI is the game board. No 3D airport required.

---

## 3. Core loop

1. Flights appear on the **Incoming Flights** list  
2. Each flight drains **Fuel** and **Patience** while waiting  
3. You choose: **LAND**, **HOLD**, or **DIVERT**  
4. The runway stays busy after each landing  
5. Survive **90 seconds** without a crash → letter grade  

**Fail rule:** any crash = immediate **SHIFT FAILED (F)**.

---

## 4. Player verbs (what each button does)

| Action | Effect | Tradeoff |
|---|---|---|
| **LAND** | Clears the flight (+100, +25 if Pat ≥ 50) | Needs a free runway |
| **HOLD** | Fuel burns slower | Patience drops 3×; LAND locked; max 2 holds |
| **DIVERT** | Removes the flight safely | Always costs score (worse if the plane was healthy) |
| **RADIO** *(hijack)* | ~60% chance to resolve (+100) | Failure = crash = F |
| **EMERG** *(hijack)* | Force land (+150) | Locks runway for 10s |

Divert cost is shown on the button so the penalty is never a surprise.

---

## 5. Systems under the hood

### Fuel
Physics fail. Hits 0 → crash → F.

### Patience
Human fail. Hits 0 → forced divert (score hit, not a crash). Drops faster when the sky is crowded or the runway is busy.

### Airspace cap
Max **5** waiting flights. A 6th arrival crashes the shift.

### Rare hijack
After a short warmup, a flight can flip to **HIJACK** with a countdown. Only one at a time. Respond with RADIO / EMERG / DIVERT — or timeout into a crash.

### Scoring & grades
| Grade | Score |
|---|---|
| A | 650+ |
| B | 400+ |
| C | 220+ |
| D | 0+ |
| F | Below 0, or any crash |

---

## 6. Design goals

1. **Readable stress** — warnings, timers, and inverted rows do the talking  
2. **Meaningful choices** — HOLD and DIVERT are tools, not decoration  
3. **Hard fail** — one crash ends it; spam-LAND is not a free win  
4. **Presentation-length session** — a full shift is ~90 seconds  

---

## 7. Tech

- **Engine:** Godot 4  
- **Language:** GDScript  
- **Structure:**  
  - `main.gd` — gameplay, scoring, shift, hijack  
  - `dashboard_visuals.gd` — presentation-only row styling  
  - Theme + NinePatch panels + LazyFox pixel font  
- **Art:** black/white icon + panel pack, custom logo  

Gameplay and presentation styling are separated on purpose so the board can change look without rewriting rules.

---

## 8. Live demo script (~2 minutes)

1. **Open on the board** — “This is your shift. 90 seconds. One runway.”  
2. **Point at Fuel / Pat** — “Two clocks. Physics and people.”  
3. **Land one plane** — show runway Occupied timer  
4. **HOLD one plane** — “Buys fuel time, burns patience, locks LAND”  
5. **Hover DIVERT** — show the live score cost on the button  
6. **If a hijack appears** — narrate RADIO vs EMERG vs safe DIVERT  
7. **End screen** — letter grade + New Shift  

Backup line if no hijack shows: “Hijacks are rare on purpose — when they hit, the whole board changes.”

---

## 9. What I’d add next (if I had more time)

- Short audio stingers (land / warn / hijack / fail)  
- A 10-second interactive tutorial before shift 1  
- Gate / departure pressure as a second layer  
- Web export on itch.io for sharing  

---

## 10. Closing line

**RUNWAY** turns a simple arrival list into a crisis dashboard: manage the queue, read the clocks, and don’t crash the shift.

---

### Speaker notes (quick)

- Keep the talk under 5 minutes; let the demo carry it.  
- If the room asks “why divert?”: healthy divert ≈ −90; critical divert ≈ −20.  
- If asked about difficulty: one crash fail is intentional — competence, not attrition.  
- Local backup: run the Godot project with **F5** if the web build isn’t ready.  
