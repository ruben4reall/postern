# Changelog

## 2.0.0 (unreleased)

Postern 2: one core for macOS, Linux and Windows, new tools and prompts, and a new overview.

- **Postern for Linux.** A per-user core that systemd starts on demand, the relay MCP apps launch, a GTK 4 and
  libadwaita app in Proton's colors, and a full command line (`postern setup`, `postern tools`, `postern apps connect`,
  `postern approvals` for servers without a desktop, `postern doctor` to check an installation). Every email and deletion is approved in Postern's window, then
  proved by polkit: your password, or your fingerprint where fprintd is set up. Secrets live in the desktop's keyring
  (Secret Service), and every message is read by a fresh process locked in with seccomp, Landlock and limits.
  Packages for Ubuntu, Debian and Fedora, and an archive with an install script for the others.
- **Postern for Windows, in preview.** The same core, the relay and the command line, with approvals signed by
  Windows Hello (face, fingerprint or PIN) and checked by the core, secrets sealed with DPAPI, and the message reader
  in an AppContainer. The relay and the command line only talk to a core that runs as you, never to another
  account's program holding Postern's pipe name. One archive with everything it needs, Swift and Visual C++
  runtimes included. Approvals open in a console until the Windows app comes.
- **Quick start.** Read only, Assistant or Full: a set of tools in one step, with one approval, the same three on
  every system.
- **Replies and forwards as drafts.** `draft_reply` and `draft_forward` save them in Drafts. Proton drops a draft's
  In-Reply-To and References, so Postern remembers them and puts them back when the draft is sent: the answer stays
  in its conversation.
- **Read faster.** `get_messages` reads up to ten messages in one call, and `search_messages` searches every mailbox
  you let apps see with `mailbox: "*"`.
- **Who fills your inbox.** `top_senders` counts the newest thousand messages of a mailbox by sender, domain or
  recipient: the newsletters to clean up, or the people you write to most.
- **Prompts.** Six ready-made requests that apps show as slash commands: `triage_inbox`, `draft_replies`,
  `follow_ups`, `find_invoices`, `clean_up_newsletters` and `weekly_digest`, each listed only when the tools it needs
  are on.
- **When Proton blocks sending.** A send refused because Proton banned the account for a while is `proton_blocked`,
  and a batch stops and tries again six hours later instead of failing every email after it. Postern remembers each
  time Proton itself said stop, and how many emails had left in the day before: the closest anyone gets to a paid
  account's real limit, shown in Security.
- **A new overview on the Mac.** Quick start cards, today's sends against your limits, two weeks of activity in a
  chart, each app with its own icon, and Proton's refusals under its limits by plan.
- **Sending limits you type.** Click a limit, type the number you want, and save: one Touch ID raises both, and
  lowering them never asks. Set to Maximum takes them to 300 an hour and 1,000 a day in one step.
- **Proton's limits, plan by plan.** The Security pane lists what Proton allows on each plan: 50 an hour and 150 a
  day on Proton Free, no fixed number on paid plans, where the limit follows the account's reputation, and 100
  recipients per email on every plan.
- **A batch that waits for Proton.** When the account reaches Proton's own sending limit, the batch waits an hour, as
  Proton asks, and sends the same email again. Apps get the new `proton_limit` code.
- **Words for every system.** What apps read no longer names Touch ID or the Mac: approvals come from Windows Hello
  and polkit too.
- **A new icon in Bridge's purples.** The wall, the stone and the door keep their shapes and take the purples of
  Proton Mail Bridge, in gradients lit like Bridge's own icon and with a soft shadow of their own colour, on a white
  ground, a Carbon ground in dark mode, on the Mac and in the Linux app.
- **Never a change twice.** When the connection to Bridge breaks after a move, a flag or an erasure went out, Postern
  no longer runs the whole operation again on a fresh session: a move into Trash replayed from a view Bridge had not
  updated could erase the message for good. Apps are told the change may be done in part, and to search again.
- **A frozen Bridge, named.** When Bridge takes the login and never answers, as Bridge 3.27.2 did behind a creation
  that never finished, Postern says Bridge is stuck and must be reopened, and leaves it alone for a minute instead of
  adding a waiting login with every call. Folders and labels are created two seconds apart, which is what froze it.
- **A slow message no longer holds up the others.** A message that keeps the reader busy past its time ends the
  reader, and the next message goes to a fresh one.
- **Smaller fixes.** The relay forgets requests once answered, so a lost core answers only the ones still waiting; a
  request over 40 MB gets an error instead of silence; a policy written by a newer Postern keeps its switches; a
  deletion whose ids are all out of date says so instead of opening an empty panel; the SMTP handshake has a deadline.
- **Your Proton Drive, through Postern (Mac).** A new Drive group of tools reaches one folder of Proton Drive: the
  folder Proton Drive's app keeps in sync, or a folder inside it, chosen in the Tools pane with Touch ID. Apps list,
  search and read files (in the sandboxed reader, like attachments), create folders, write new files, save an email's
  attachment, copy files between the Drive and Downloads › Postern, move and rename. Emails can carry Drive files
  (`drive_attachments`, with `{{name}}` in a batch, so each application takes its own letter), shown on the panel
  before they leave. Nothing is ever replaced, programs and scripts are refused, links, hard links and hidden files are
  never followed, and each move to the Trash waits for a panel that lists every file, then Touch ID. Postern never
  talks to Proton Drive's servers. Until a folder is chosen, apps do not see these tools.
- **Postern Dev, beside Postern.** `scripts/build-dev.sh` builds the same app under its own name, Keychain group,
  Mach services, launch agent, Downloads folder and client entry, with no update feed, so a new version can be tried
  on a Mac where Postern is in use without touching it. The entitlements now follow the bundle identifier.

## 0.3.0 (2026-11-11)

- **The look of Proton Mail.** Proton's purple frame in light and its Carbon theme in dark, a sidebar that lists
  the panes with counters as Proton's navigation does, warm grey cards, radius 8 buttons, Proton's switch, solid
  badges and banners. The approval panels show the email the way Proton shows an opened message, and their action bar
  is Liquid Glass, with a Send button that stays solid purple. Text on Proton's orange is black, as in Proton.
- **Postern speaks your language.** The window, the menus, the approval panels and the Touch ID prompts are in
  English, French, German, Spanish, Italian, Portuguese, Dutch, Polish, Japanese, Chinese and Korean, and follow the
  language of your Mac. Counts take their plural forms, and Proton's folders keep the names Proton gives them in your
  language. Apps still receive Postern's answers in English, the language every model reads best.
- **Forgotten files caught in eleven languages.** `w załączniku`, `添付`, `附件` and `첨부` join the words that announce
  a file, and the confidentiality footers that mention attachments are recognized in more languages.
- **The README and the website in the same eleven languages**, with a language menu and links search engines follow.
  Postern is made in Switzerland, in the canton of Valais.

## 0.2.0 (2026-11-11)

- **Listed as Proton Mail in your apps.** Postern's entry is now named `proton-mail-postern`, and it introduces
  itself as "Proton Mail (Postern)", so apps and their tools say which mailbox they reach. An entry made by an
  earlier version keeps working, and Connect renames it.
- **Your settings files stay as you wrote them.** Connecting an app now edits its settings file in place: your
  comments, the order of your keys, your numbers and your indentation stay, where Postern rewrote the whole file
  before.
- **Hidden text, caught in more disguises.** Styles are now worked out the way a browser works them out: `<style>`
  rules by importance, specificity and order, then the element's own style, invalid values dropped, comments and
  escapes decoded, shorthands, custom properties (`var()`) and inheritance followed, nested rules and `@layer`,
  `@container` and `@supports` blocks read through. On that, text is judged by its contrast with what is behind it
  in every CSS color form (`rgb`, `hsl`, `hwb`, `lab`, `lch`, `oklab`, `oklch`, `color()`, `color-mix()`, system and
  named colors, the old `<font color>` rules), at the size it is drawn after zooms and scales, and through filters,
  transforms, clips, margins, offsets, letter spacing, `content-visibility`, a closed `<details>` or `<dialog>`, and
  rules for positions or for `:not(:hover)`. Remote background pictures count as not loaded, as in Proton, and
  pictures carried in the email do not count either: the color behind them does. Gradient and outlined headlines
  still show.
- **A message built to stall the reader is refused.** Before parsing, the page is measured the way the parser builds
  it; one nested more than 1,000 levels deep, with more than 150,000 elements or megabytes of styles, which no real
  email has, is not rendered, and the app is told why. Hidden parts are marked instead of removed one by one, every
  walk through a page is a loop, and thousands of random and broken messages and pages run in the tests.
- **Attachments with a stray character are read whole.** A base64 attachment with one character too many at its end,
  or made of pieces put end to end, used to come out empty.

- **No more emails without their files.** An email whose subject or text says a file is attached (`ci-joint`,
  `pièce jointe`, `en PJ`, `attached`, `anbei`, `adjunto`, `in allegato`, `em anexo`, `bijlage`…) and carries none is
  refused before it is saved or shown, so the app attaches what it forgot; `no_attachment` says when no file is meant.
  Every answer names the files that left, with their sizes.
- **Attach files from anywhere an app can reach.** Besides the outbox, `inline_attachments` takes files the app wrote
  itself (text, or base64 for anything else), and `email_attachments` attaches files of emails it can read, such as
  an invoice sent on to your accountant. `reply_to_message` and `forward_message` take files too.
- **Every draft is checked after it is saved.** Postern reads back how many files Bridge kept; a draft that lost one
  is removed and the call says so (`attachments_lost`), instead of an email leaving later without them.
- **Batches of 5,000.** `create_drafts` and `send_drafts` take up to 5,000 drafts. Approving a batch keeps only each
  email's digest, and each email is composed again from its draft when its turn comes: thousands of emails never sit
  in memory, and a draft you change in Proton after approving it does not leave.
- **Batches that survive a restart.** An approved batch is sealed on disk as it goes, under a key in Postern's
  Keychain. After a restart of the Mac or of Postern it comes back in the Overview, and goes on when you choose Resume
  with Touch ID. An email caught mid-send comes back `uncertain`, never sent twice.
- **No second panel when an app calls again.** `send_drafts` answers within a minute, with the outcome or with its
  batch id while the panel is open, so apps with short timeouts no longer give up and call again; the drafts of a
  batch stay held until it ends.
- **Higher limits for those who need them.** The window now allows up to 300 emails an hour and 1,000 a day (Touch
  ID), with a reminder that Proton sets its own limits.
- **Works with every MCP app.** One click connects Cursor, VS Code (Copilot), Windsurf, Gemini CLI, Kiro and Cline,
  besides Claude Code, Claude Desktop and Codex (which ChatGPT's Mac app shares). Any other app gets the entry to
  paste, in its own format: JSON, VS Code, Zed, TOML, OpenCode, Goose, Continue.
- **Every model reads every answer.** Claude Code, VS Code and Codex give the model only the structured part of a
  result, Cursor and Gemini only the text: each answer now carries Postern's sentences in both. Schemas keep to what
  Gemini and OpenAI's models accept, and the instructions are shorter and depend on the tools you turned on.
- **Lighter for the model.** Tool descriptions were trimmed: every tool on now costs about 8,500 tokens, read once.
- **A Proton look.** Postern's window and panels take Proton Mail's colors: the deep purple sidebar, the purple
  accent, Proton's green, orange and red for states, and its badges.
- **Updates are named in the window.** When a check finds a new version, a bar at the top of the window says so.
- **Postern no longer stays closed after starting on a locked Mac.** macOS keeps the Keychain closed until the Mac is
  unlocked, so a Postern started then, after an update or a crash, said it was not set up until it was restarted. It
  now says to unlock the Mac and serves again as soon as it can read its settings.

- **Send from your aliases.** Add an alias of your Proton account under Send from in Postern's window (Touch ID);
  `send_message`, `create_draft`, `update_draft` and `forward_message` take `from`, replies leave from the address
  the original was sent to, and `list_addresses` lists them. Any other From is refused (`sender_not_allowed`), and a
  draft written from an address you did not add is not sent.
- **Write drafts from one template, or from a spreadsheet.** `create_drafts` fills `{{name}}` in the
  subject, body and attachment names with each draft's values, for example one application per company with its own
  letter. The values can come from a CSV or JSON file in the outbox, one row per draft, as Numbers or Excel export it.
  Every draft is checked before any is saved, so a missing value or file stops the batch instead of leaving half of
  it; `dry_run` shows the first draft without saving anything. With `send_drafts`, hundreds of applications take two
  calls and one Touch ID.
- **Sort by search.** The organize tools take `search` instead of ids, to archive, move, label, star or mark as read
  every message a search finds, up to 1,000 at a time, such as the newsletters older than a month. `dry_run` lists
  them first and changes nothing. A search must name a condition besides its mailbox.
- **Find the people who have not answered.** `awaiting_reply` lists who you wrote to without an answer, the longest
  wait first: the follow-ups to write, such as job applications with no news. An answer is a reply in the
  conversation, or a later email from the same address or company domain, Spam included.
- **Read attachments without saving them.** `read_attachment` returns the text of a PDF, of a scanned PDF or a photo
  of a document (recognized on your Mac by Vision), of text, CSV, JSON, calendar and contact files, and of HTML as a
  person would see it. Everything is read in the sandboxed reader and marked untrusted, like the email it came in.
- **Conversations still load when you hide a mailbox.** Hiding a mailbox also hides All Mail, which left every
  conversation empty; `get_thread` now looks folder by folder then. It also reads only the header of the message
  instead of downloading it with its attachments.
- **Drafts keep their attachments when they are sent.** `send_draft` sent the text of a draft without its
  attachments, and `update_draft` dropped them too. Both now carry them, the panel lists them, and the bytes that
  leave are the ones you approved. If you sent drafts with attachments through 0.1.1, check your Sent folder.
- **Send a batch of drafts with one Touch ID.** `send_drafts` takes many drafts, or every draft a
  `create_drafts` batch saved, and shows them all on one panel: who they go to and from, the files and their total
  size, then each email with its recipients, warnings, subject, the start of the text and its attachments, with a
  filter to find one. Untick any that should wait, and one Touch ID sends the rest. Each email is still approved for
  its exact bytes. The tool is off until you turn it on.
- **Long batches pace themselves.** Approved emails leave one by one, two seconds apart for a short batch and thirty
  for a long one (`spacing_seconds` changes it), and when your hourly or daily limit is reached they wait for room
  instead of being refused. The panel says when the last should leave; `start_at` schedules the first, up to thirty
  days ahead. The Overview pane follows each batch with a Stop button, and `batch_status` and `cancel_batch` let apps
  do the same. Pausing Postern holds a batch; a draft leaves Drafts only once its email is sent, and deleting a draft
  holds its email back. No draft is sent by two batches, each email takes its place in the limits as it leaves, and
  it carries the time it leaves.
- **Attachments from folders inside the outbox**, such as `Letters/Acme.pdf`, and `list_outbox` lists what is there.
  A file attached to many drafts is read once and held once in memory.
- **Clearer sending errors.** An email Proton refuses comes back as `send_refused`, and one whose connection broke
  while Bridge was taking it as `send_uncertain`, so it is not sent twice by mistake. A batch retries an email Bridge
  did not take, and goes on past one Proton refused.
- **`update_draft` takes `attachments`** to replace a draft's files; without it, they stay.
- **Calls are up to 2.5 times faster.** After each call, Postern reread and rechecked its whole activity log, and
  the next call waited for it. It now checks only what was added since, with a full check every five minutes.
- **HTML emails no longer come out empty.** Font size and color are judged where the text inherits them, so a
  layout that sets a zero font size on a wrapper keeps its text, and rules meant for phones, print or dark mode no
  longer hide the desktop version. White text on a dark background set by a style sheet stays; text hidden by a
  style sheet class is now removed too.
- **Calls made at the same time no longer hang.** Two apps, or one app calling two tools at once, could leave a call
  waiting until the client gave up. Postern now runs them one after the other on its Bridge session.

## 0.1.1 (2026-10-18)

Postern now updates itself.

- **Check for Updates** in the Postern menu and in the menu bar icon's menu. When a version is waiting, both items
  name it.
- **Automatic checks only if you say yes.** Postern asks once, over its window; Security › Updates changes it later.
  Once a day, it reads the list of versions on getpostern.vercel.app and downloads updates from GitHub.
- **Signed end to end.** The list of versions and every update are signed with Postern's own key (EdDSA), checked
  before anything is opened, and nothing installs until you click Install and Relaunch.
- **The only connection besides Bridge**, now named in the threat model with what it reveals: your IP address and
  Postern's version, nothing else.

## 0.1.0 (2026-10-18)

The first public version.

- **Read**: list mailboxes, search, read messages and conversations, cleaned of hidden text and invisible
  characters, with a sender verdict. Save attachments to `~/Downloads/Postern`.
- **Organize**: read, unread, star, move, archive, labels, new folders and labels, each change read back from Bridge.
- **Drafts**: write, change and delete drafts.
- **Send**: new emails, replies, forwards and drafts, each approved on a panel that shows everything, with Touch ID.
  Limits per hour and per day, allowed and trusted recipients, warnings about where recipients came from.
- **Delete**: move to Trash, or erase what is already in Trash or Spam, each time on a panel with Touch ID.
- **The app**: a main window with tiles for tools, mailboxes, apps, activity and security; one switch per tool behind
  Touch ID; hidden mailboxes; pause, also when the screen locks; one-click connection to Claude Code, Claude Desktop
  and Codex; a chained activity log.
