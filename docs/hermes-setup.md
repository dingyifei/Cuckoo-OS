# Hermes for the glasses: the server side

Cuckoo OS can send your spoken questions to your own Hermes agent (Settings › Hermes). This page is what you do on the server first. The names of settings are those in Hermes' public source of October 2026; check them against the documentation of your version.

**Why a profile of its own.** The key of Hermes' API server opens everything that Hermes may do, terminal included. So the glasses get a profile that can do little, with its own key. A lost phone then means changing one key. The price: this profile does not know what you told your main Hermes, unless you connect the same calendar, mail, notes or memory to it.

**Why reading only.** The glasses hear people near you, and what they say can become a question. Hermes does not ask by itself before a tool sends or changes something.

## Steps

1. **Make a profile** for the glasses, for example `glasses`.
2. **Switch on the API server** for it, with a new random key of 32 to 256 characters: letters, digits, `-` and `_`. Don't reuse the key of another profile.
   - To reach several profiles at one address (`/p/glasses`), set `gateway.multiplex_profiles`. A profile with a port of its own works without it; its address on the phone is then `https://<server>:<port>`, without `/p/`.
3. **Put it on your private network only**, with HTTPS and a certificate the iPhone accepts. The phone reaches it through your VPN app. The app takes no plain HTTP, but it cannot tell whether an address is private: that is up to you.
4. **Take Hermes' own tools away** except web search and web reading. Leave memory on only if you want this profile to keep notes about you.
5. **Connect your calendar, mail and notes for reading.** For each tool server, list the reading tools under `tools.include` and nothing else.
6. **On the phone**, open Settings › Hermes › Connection, enter `https://<server>/p/glasses` and the key, tap Test connection, then Save. To avoid typing the key, put a file `CuckooHermes.json` into the RayNeo app's Documents folder and open the Hermes page or start the app. The app reads the file and deletes it, also when it doesn't accept the address or the key in it:

   ```json
   {"address": "https://<server>/p/glasses", "key": "<the key>"}
   ```

   The Files app doesn't show that folder. Copy the file from the Mac that you signed the app on, then delete it there:

   ```bash
   xcrun devicectl device copy to --device "<your iPhone>" --domain-type appDataContainer \
     --domain-identifier com.rayneo.venus.pub --source CuckooHermes.json --destination Documents/CuckooHermes.json
   ```

7. **Turn on Answer with Hermes** and ask something short. The choice goes back to RayNeo assistant each time the app starts.

Test connection asks `GET /v1/capabilities` and needs `run_submission`, `run_events_sse`, `run_stop` and `runs_idempotency`. If it says "No Hermes at this address, or it is too old", look at that answer yourself: how the app reads it is untested against a real server, so the message can be wrong. You can save the connection and ask questions without the test.

## Later: tools that send or change something

Do this only after reading works, and one tool server at a time.

1. Set `trust: untrusted` on every tool server that can write. Hermes then asks before each tool the server doesn't mark as read-only. Without this setting it runs them unasked.
2. `trust` covers tool servers only, so Hermes' own writing tools stay off.
3. **Test it on the server first**, with something harmless such as a mail to yourself. It must give an `approval.request`, and refusing must stop it.
4. The question names the tool and the server, but not the recipient or the text. To see those on the phone, add a `pre_tool_call` hook that answers `{"action": "approve", "message": "To Anna: …"}`, with `fail_closed: true`. Such a hook must be allowed once on the server, and `approvals.mode` must not be `off`.

A question that Hermes could not take can arrive up to 23 hours later. The phone says when it was asked and, if no earlier try can have arrived, when it was sent. Hermes tells its model the date a conversation began, not the time, so do not rely on it to notice that a question is old: keep tools that act behind a question.

If you ask the same question again after a try that hung, the app looks for the earlier run and stops it once Hermes has the later one. Until then Hermes may work on both. With tools that act, the thing may then be done twice.

The phone answers with "once" or "deny", never with "always". If nobody answers, Hermes refuses by itself, after five minutes by default.

## What goes where

| What | Where |
|---|---|
| Your voice, and the question as text | RayNeo's cloud, as without Hermes: it recognizes the speech |
| The question, when it was asked, a short note on how to answer, a random conversation name | Your Hermes. It keeps the conversation and may write memories from it |
| A question that Hermes can't take now, up to 10 | A file on the phone, readable only after the first unlock and left out of backups, until Hermes takes the question or you delete it. One older than 23 hours is deleted the next time the app runs |
| The last 25 questions and answers | The phone's memory, until the app quits |
| Hermes' ID of a task that still runs, when it was asked and its conversation name | The app's settings on the phone, which are part of its backups, until the task has ended |
| The address, and the name of the conversation that the next question goes on with | The same settings: the address until you tap Remove Hermes, the name until then, or until you tap New conversation or clear the conversation memory |
| The first 100 characters of an answer that comes after the glasses' turn is over: a long task's, or a waiting question's | A notification, readable on the lock screen if your iPhone shows previews there |
| The key | The phone's Keychain, until you tap Remove Hermes |
