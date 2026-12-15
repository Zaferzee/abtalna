# WAEI Interactive Learning Engine — AWT-002, AWT-001 and AWT-003

AWT-002 (التصيد الإلكتروني) is rebuilt as a five-stage interactive experience. It is still **the same content item**: id, owner,
entity targeting, authorization, assessment, attempts, results and reports are unchanged. Only the employee page renders
differently. The standard reader stays available at `/Content/Details/{id}?mode=text` for accessibility, printing and review.
Everything runs locally: there is no CDN, no external request and no new database table or migration.

Screenshots (real, from the running application): [screenshots/interactive-phishing-v4](screenshots/interactive-phishing-v4/).

## 1. Research: what was used, and from where

The following sources were opened and read during development; only these are cited.

| Source | What we took from it |
|---|---|
| NCA — Cybersecurity Awareness hub, awareness sessions, exhibition, Aamn program, toolkit for national entities<br>https://nca.gov.sa/en/cyber-awareness/ (and its sub-pages) | Sessions for "employees at all levels" explicitly include *Social Engineering and Phishing* and *the user's role*. The exhibition presents concepts "in innovative and interactive ways", with pavilions for *Cyberattack Simulation* and *Interactive Experience*. The toolkit stresses "the individual's role as a frontline defense". → Simulation-first, the employee as the defender, short positive messages. |
| ECC-2:2024 (official PDF on cdn.nca.gov.sa) | Verified text: **1-10-3-1** "Secure handling of email services, especially phishing emails". 1-10-1: the awareness program is "delivered through multiple channels". → The governance mapping of AWT-002 is 1-10-3-1. The lesson also covers QR codes, links and chat, because ECC asks for the most important and latest threats. |
| NIST SP 800-50 Rev. 1 (Sept. 2024)<br>https://csrc.nist.gov/pubs/sp/800/50/r1/final | The program "should encourage behavior change". Interactive elements and phishing-response tracking are listed as learning measures. Exercises "should not be punitive, nor should any employee be called out for their response". → Learn-from-your-decision instead of a wrong mark, a non-punitive tone, and reporting as the target behavior. |
| UK NCSC — How to spot scam messages<br>https://www.ncsc.gov.uk/collection/phishing-scams/spot-scams | Tell-tale signs: **authority, urgency, emotion, scarcity, current events**. "Don't use the numbers or address in the message." Wariness of QR codes in emails. → The indicators in stage 2, the "independent channel" rule and the QR case. |
| Microsoft Defender — Attack simulation training<br>https://learn.microsoft.com/en-us/defender-office-365/attack-simulation-training-get-started | Techniques: *Credential Harvest*, *Link in Attachment* (a link inside an attachment), *Drive-by URL*. Realistic payloads and landing pages. → The `.pdf.htm` attachment and the fake login page, as a safe in-page simulation only. |
| Hoxhunt — phishing training<br>https://hoxhunt.com/blog/phishing-training | "Reporting takes one click and the employee gets instant feedback". Measure the reporting rate and time-to-report, not completion. Avoid punishing. Rising difficulty. → A visible "report phishing" button, the protection path in stage 3, and a harder, different stage 4. |
| KnowBe4 — Security awareness training<br>https://www.knowbe4.com/products/security-awareness-training | Real-time, contextual coaching at the moment of risk. → Explanations appear exactly where the learner acted: the evidence notebook, the verdicts, the link anatomy. |

**Not read, so not cited:**
- Google Jigsaw's quiz is a JavaScript application, and rendering it was blocked in this environment.
- CISA's page returned 403 to automated requests.
- cert.gov.sa returned no readable text.
- The Haseen toolkit requires an entity account, so no Haseen material is used.

No text, image, logo or design from any source is copied. All scenarios, names and domains are original and fictional (`jiha.gov.sa` = "the entity").

### Ten ideas, scored (5 = best)

| # | Idea | Learning value | Appeal | Fit for all employees | Ease of use | Technical cost (5 = cheap) | Reusable | Used in AWT-002 |
|---|---|---|---|---|---|---|---|---|
| 1 | **Decision moment**: commit to a first instinct before any teaching | 5 | 5 | 5 | 5 | 5 | 5 | ✔ stage 1 |
| 2 | **Consequence replay** of the learner's own choice, plus the better path | 5 | 5 | 5 | 5 | 4 | 4 | ✔ stage 3 |
| 3 | **Evidence hunt** on clearly marked parts of a real email | 5 | 4 | 5 | 4 | 4 | 5 | ✔ stage 2 |
| 4 | **Hover/focus to reveal** the real sender and link destination (a real-client habit) | 5 | 4 | 5 | 5 | 5 | 5 | ✔ stage 2 |
| 5 | **Link anatomy**: read the domain from its end, including the learner's own wrong pick | 5 | 4 | 4 | 4 | 5 | 5 | ✔ stage 4 |
| 6 | **Multi-channel transfer**: QR poster, link and work chat (a compromised colleague) | 5 | 5 | 5 | 4 | 4 | 5 | ✔ stage 4 |
| 7 | **One-click report** as the hero behavior, showing who it protected | 5 | 4 | 5 | 5 | 5 | 4 | ✔ stages 1–3, 5 |
| 8 | **Three-step rule** (توقف — تحقق — بلّغ), each with a one-second question | 4 | 4 | 5 | 5 | 5 | 5 | ✔ stage 5 |
| 9 | Adaptive difficulty across modules (by previous mistakes) | 5 | 3 | 4 | 4 | 2 | 5 | later (needs cross-module data) |
| 10 | Real simulated phishing campaigns by e-mail | 5 | 3 | 3 | 3 | 1 | 4 | out of scope (sends real mail) |

## 2. The creative concept: «لحظة القرار» — you are the employee

- **What the learner sees.** The opening follows the approved reference composition: the title and four decisions on one side; on the other, a photograph of a Saudi employee at his desk, with a **real email client** (HTML, not a picture) placed over the edge of the photo. The palette is formal: navy, white, one green accent for actions and progress, and red only for danger.
- **The core move.** The learner commits to a first instinct with no answer revealed. They investigate the message themselves. Then they **watch what their own decision would have caused**: minute by minute, with their account then sending the same message to 86 colleagues. The scene then rewinds to show how verifying and reporting protects those same colleagues.
- **Transfer.** Stage 4 changes channel (a QR poster, a link, a work chat), so the rule is learned as a principle, not as "this one email".
- **The close.** A three-step rule the employee can recall in one second.
- **Using the reference image.** It set the **quality bar** and the composition logic: a cinematic scene, a realistic email, four decisions and a five-stage journey. It is not reproduced. The scene, layout and stages are original. The UI is real components, not an image with fake buttons.

## 3. Stages

| Stage | What the learner does | Why |
|---|---|---|
| 1. لحظة القرار | Reads the email in the scene and picks one of 4 plausible actions (radiogroup; arrow keys work). No answer is revealed yet. | The commitment makes the consequence personal (decision-based learning). |
| 2. التحقيق | Inspects the real email. Hovering or focusing reveals the true sender (`jiha-gov.com`) and link destination (status bar). The 5 inspectable parts (spoofed sender, urgency, secrecy, login link, `.pdf.htm` attachment) are marked with a dashed outline, so it is clear what to inspect. An evidence notebook explains each indicator and "how to check". The learner can continue after 3; a reveal is offered after 2 picks. | Builds the observation habit, simply. |
| 3. الأثر | A replay of their own choice: link, reply or attachment each has its own opening step. Credentials go to a fake page, the attacker gets in, and the mail spreads to 86 colleagues. Then the better path: verify by a known number, report, domain blocked, 86 colleagues protected. Both paths can then be compared. | Learn from the mistake without shame (NIST: non-punitive). Reporting is shown as protecting others. |
| 4. التحدي | Three different situations: a QR poster ("scan before opening" reveals the URL), "which link really belongs to jiha.gov.sa?" with link anatomy, and a real colleague's (compromised) chat account asking for a verification code. Each gets a verdict, an explanation and a rule. | Transfer to other channels and harder cases. |
| 5. الخلاصة | توقّف — تحقّق — بلّغ, each with a one-second question. The **reading-and-learning acknowledgment** (the item's real acknowledgment, recorded with date and time and shown in reports) is shown when the item requires it; the assessment waits for it. The training summary (first decision, indicators, cases) is clearly marked as not part of the official grade. The **«إنهاء المادة والانتقال إلى التقييم»** button posts to the existing assessment Start (it becomes "continue" or "view result" according to the learner's real status). | A memorable takeaway, then the official assessment. |

## 4. Engine and integration

- **Files:**
  - `Services/InteractiveLessons.cs`: maps starter codes to experiences (`AWT-002 → phishing`). Starter codes are stable across installations, unlike database ids.
  - `Controllers/ContentController.Details`: unchanged visibility, preview and assessment logic. When an experience exists and `mode != "text"`, it renders `Views/Content/Experience.cshtml`.
  - `Views/Shared/_LayoutLab.cshtml`: an immersive layout with no app shell. It uses the same branding (`theme.css`), fonts and icons.
  - `Views/Content/Experiences/_Phishing.cshtml`: the lesson markup (real components; the email helper is reused in stages 1 and 2).
  - `wwwroot/js/waei-lab.js`: the engine, with no dependencies. It handles stages, the step bar, focus, live announcements, persistence and five reusable components: `decision`, `investigate`, `consequence`, `challenge`, `reinforce`.
  - `wwwroot/css/waei-lab.css`: the design system (`wl-` prefix, RTL first).
  - `wwwroot/img/waei/phishing/employee-desk.jpg`: the opening photograph (see section 7).
  - `Views/Content/Experiences/_LabHeader.cshtml`, `_LabAck.cshtml`, `_LabAssessment.cshtml`: shared by every experience (header and steps; the reading-and-learning acknowledgment; the hand-off to the official assessment).
  - `Views/Content/Experiences/_AcceptableUse.cshtml`: AWT-001 (section 8).
  - `Services/ControlTexts.cs`: the official Arabic wording of the referenced ECC controls, **for administrators only** (see below).
- **Adding another experience.** Write a partial with `data-wl-stage` sections that use the existing components, and add a line to `InteractiveLessons`. There is no authoring platform, by design.
- **Training state.** It lives in `localStorage` only (`waei-lab:v1:{userId}:{contentId}:{version}`). It survives a reload and back-navigation, and is never sent to the server. **Official results are untouched.** The lesson creates no attempt, acknowledgment or completion; the official assessment starts only through the existing `POST /Assessments/Start/{id}`, which still enforces visibility, attempts and the acknowledgment gate.
- **Preview.** An administrator viewing an unpublished item gets the experience in preview mode, and the assessment button is disabled.
- **Security.** The page has no inline script (CSP-compatible), no external resource and no real link (the phishing link, attachment and login page are inert simulations). There are no input fields, so nothing is collected.

## 4a. Control references: administrators only

Employees never see control numbers or their text. When an administrator adds or edits a starter item in the authoring wizard, the header shows the starter code, the guidance reference and a collapsible **«دليل المرجع التنظيمي (للمسؤول فقط · لا يظهر للموظفين)»** panel.

The panel gives the official Arabic wording of each referenced control. The wording was verified visually against the official NCA PDF (ECC-2:2024, Arabic), because its text layer cannot be extracted. Verified controls:

| Control | Topic |
|---|---|
| 1-10-1 | Awareness program delivered through multiple channels |
| 1-10-3 / 1-10-3-1 | Email and phishing |
| 2-1-3 | Acceptable use policy: defined, documented, approved and published |
| 2-1-4 | Acceptable use policy: applied |

Any other reference is shown by its number alone, with a pointer to the official document.

## 5. Accessibility

- **Keyboard and focus:**
  - Everything is a real button with a visible focus ring.
  - The decision is a radiogroup with arrow keys.
  - Focus moves to each stage heading, and an `aria-live` region announces stage changes, findings and verdicts.
  - There is a skip link.
- **Not colour alone:** findings show a number, an icon and text; verdicts are shown in words.
- **Motion and contrast:**
  - `prefers-reduced-motion` turns animations off, and the consequence replay appears at once.
  - Light email surfaces on a dark stage keep body text at high contrast.
  - Forced-colors mode is respected.
- **Alternatives and layout:**
  - The scene has alternative text, and the full text version is one click away in the header.
  - The layout is tested at 1920×1080, 1440×900, 768 and 390 px, with no horizontal overflow on any stage.

## 6. Verification

| Area | Result |
|---|---|
| Integration tests | `InteractiveLessonTests`: experience only for AWT-002; text mode; other items unchanged; viewing records nothing; the final button starts the official assessment; continue and result states; the report shows the pass; preview for unpublished items, 404 for employees. `StarterContentPackTests` was updated for the text-mode reader. |
| Browser acceptance | `tests/ui/interactive-phishing-acceptance.mjs`, 33 checks: keyboard-only use, reload persistence, navigation, the safe path then what-if, gates, the control text, the acknowledgment before the assessment, link anatomy, summary accuracy, the official Start → Take hand-off, reduced motion, four viewports, no external request, no console error. |

## 7. Assets and known limitations

| Topic | Detail |
|---|---|
| **Opening photograph** | `employee-desk.jpg` (400×606) is cropped from the reference image provided by the product owner, which they approved as suitable. Replace it with the high-resolution original, or another approved photo, under the same file name (portrait, face in the upper middle) for sharper display on large screens. |
| **Reading-and-learning acknowledgment** | It uses the item's existing acknowledgment. An administrator enables it for AWT-002 in Content Management → edit → Acknowledgment. Suggested text: «أقر بأنني اطلعت على مادة «قبل أن تضغط… تحقق» وتعلمت خطوات التعامل الآمن مع البريد الإلكتروني ورسائل التصيد: توقّف، تحقّق، بلّغ.» When it is not enabled, administrators see a hint in stage 5. |
| **Previous attempts (v1–v3)** | The v3 hero image `phishing-hero-saudi-v2.webp` is an undecodable WebP (15 KB, VP8 header, decoding fails in ffmpeg and Pillow), which explains the missing image. The CSS was layered patches over the application shell (a `learning-mode` body class). v4 uses a dedicated layout and a clean component system instead, and keeps none of that code. |
| **Training state** | Stored per browser. On another device the learner starts the lesson again; official results are never affected. |
| **Pre-existing test failure** | `StarterContentPackTests.Foundation_v2_upgrade_refreshes_only_content_and_preserves_assessments` also fails on the untouched base branch (`claude/microlearning-foundation-v2`). It checks AWT-003's body for text that is only in its title. Unrelated to this change. |

## 8. AWT-001 «يومك مع أصول الجهة» (acceptable use)

**Concept.** A different format from the phishing lesson. The employee lives through one ordinary working day in **six moments**, each on a realistic screen:

| Time | Moment | Screen |
|---|---|---|
| 08:10 | Leaving an unlocked computer | Spreadsheet |
| 09:30 | A "free" program asks for administrator rights | Installation prompt |
| 11:00 | A trusted colleague asks for the password before your leave | Chat |
| 12:40 | The security tool slows the presentation | Security tool alert |
| 14:15 | Emailing a work file to a personal address | Compose window |
| 18:30 | Your son wants the work laptop | Home chat |

**How a moment works.** The employee decides and sees the effect immediately. A wrong choice is explained in one or two lines and can be retried, without penalty. Every correct decision adds a first-person commitment («أقفل شاشتي…») to their charter.

**The charter.** The day ends with **«ميثاق الاستخدام الآمن لأصول الجهة»**, written in the employee's name with the six commitments they built, plus a reporting commitment. They **sign** it through the item's real acknowledgment, which is recorded with date and time and appears in the acknowledgment report. The official assessment follows.

The lesson has three stages (البداية، يومك، ميثاقك), so it is short and simple.

**Mapping.** The guidance reference for administrators is ECC 2-1-3 and 2-1-4: the entity defines, publishes and applies its acceptable use policy. The employee's signature is the evidence that the policy was communicated and accepted. The commitments follow POL-001 (the acceptable use policy template), which the organization reviews and approves.

**Enable the signature.** In Content Management → AWT-001 → Acknowledgment, choose "required". Suggested text: «أقر بأنني اطلعت على ميثاق الاستخدام الآمن لأصول الجهة، وألتزم بما ورد فيه وبسياسة الاستخدام المقبول المعتمدة في الجهة.»

**Verification.**

| Check | Result |
|---|---|
| Integration tests | `InteractiveLessonTests`: the day, the charter, no control reference on the employee page, the signature recorded and unlocking the assessment, the official wording on the administrator's page. |
| Browser acceptance | `tests/ui/acceptable-use-acceptance.mjs`, 22 checks: the administrator enables the signature through the wizard; keyboard use; wrong decision, then retry; persistence across a reload; the day track; the charter in the employee's name; signing; the acknowledgment report; the official Start → Take hand-off; 1920/1440/768/390 without overflow; no external request; no console error. |
| Screenshots | [screenshots/acceptable-use-v1](screenshots/acceptable-use-v1/) |

## 9. AWT-003 «هاتفك يرن… هل توافق؟» (accounts, passwords, MFA)

**Concept.** One day of the employee's phone, in six moments shown on a realistic phone screen:

| Time | Moment | Correct decision |
|---|---|---|
| 07:45 | A sign-in approval they did not request | Deny, report |
| 07:47 | Repeated approvals (MFA fatigue) | Never approve, report |
| 10:20 | A "support" call asking for the code that just arrived | Hang up, report |
| 13:05 | A shop breach, with the work password reused there | Change the work password to a unique one |
| 16:30 | Choosing a new password | A long, unique passphrase per policy |
| 21:10 | A sign-in alert from another city | Report through the approved channel, not the link in the message |

**How it works.** It reuses the engine's `day` and `charter` components:
- each decision shows its effect at once;
- a wrong choice is explained and can be retried;
- each correct decision adds a habit to **«بطاقة حماية حسابي»**, in the employee's name.

The employee confirms the card through the item's acknowledgment, then takes the official assessment.

**Accuracy.** MFA is described as the organization applies it, according to its policies. The lesson never claims that a control requires MFA for every user.

**Guidance reference (administrators only):** ECC 2-2, 2-2-3.

**Verification.**

| Check | Result |
|---|---|
| Integration tests | `InteractiveLessonTests` |
| Browser acceptance | `tests/ui/account-identity-acceptance.mjs`: 22 checks, the same coverage as AWT-001 |
| Screenshots | [screenshots/account-identity-v1](screenshots/account-identity-v1/) |

