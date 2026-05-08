# PinGrabber

A [Chatterino](https://chatterino.com/) extension that lets you instantly retrieve the currently pinned message in any Twitch chat — complete with the original timestamp of when the message was first pinned, converted to your local time zone.

---

## Requirements

- **Chatterino 2.5.5+** or any fork based on version 2.5.5+

---

## Installation

1. Download `PinGrabber.zip` from the [Releases](../../releases) page.
2. Open Chatterino and go to **Settings → Plugins**.
3. Click the **Plugin Directory**  hyperlink, open the folder directory and extract the downloaded `.zip` file there.
4. Reload Chatterino if prompted.

---

## Commands

### `/pin`

Grabs the currently pinned message in the channel and posts it in chat, along with the exact time it was originally pinned — displayed in **your local time zone**.

> Example output: `[pinned at 9:32 PM] StreamerName: Check out my new merch drop!`

---

### `/pintimer <interval>`

Automatically re-posts the pinned message in chat at a regular interval you specify. Useful for keeping important announcements visible throughout a stream.

| Argument | Description |
|---|---|
| `<interval>` | How often to send the pin (e.g. `3m` = every 3 minutes) |

> **Example:** `/pintimer 3m` — sends the pinned message to chat every 3 minutes.

To stop the timer, use `/pintimer` again or close the tab.

---

## License

MIT
