# logiswitch

Press Easy-Switch 1, 2 or 3 on a Logitech keyboard, and your Logitech mouse goes to the same computer.

Logitech keyboards and mice switch computers separately, so you normally press a key on the keyboard and then a button under the mouse. This is one PowerShell script that links them. It uses only what ships with Windows: there is nothing else to install, and Logi Options+ is not required.

## Requirements

- Windows 11 (developed there with the built-in Windows PowerShell 5.1; Windows 10 is untested)
- A supported Logitech keyboard and mouse, connected by Bluetooth or a Logitech USB receiver
- **The same slot number on both devices for each computer.** For example, slot 1 on the keyboard and slot 1 on the mouse both go to PC A.
- The script running on every computer you switch *away from*, because that computer sends the mouse

## Install

Download [`MouseFollowsKeyboard.ps1`](MouseFollowsKeyboard.ps1), open PowerShell in the folder you saved it to, and check that your devices are found:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\MouseFollowsKeyboard.ps1 -Check
```

One device should be marked `<- keyboard` and one `<- mouse`. Then install it:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\MouseFollowsKeyboard.ps1 -Install
```

This copies the script to `%USERPROFILE%\MouseFollowsKeyboard`, starts it in the background, and adds a shortcut to your Startup folder so it runs each time you sign in. It does not need administrator rights.

Repeat on your other Windows computers. The same file works on all of them.

## Options

| Option | What it does |
|---|---|
| `-Check` | Lists the devices found and whether they can be used. Changes nothing. |
| `-DryRun` | Logs key presses without switching anything. Ctrl+C stops it. A keyboard that "reports" its keys (see below) still switches by itself. |
| *(none)* | Runs in the current window. Ctrl+C stops it. |
| `-Install` | Starts it now and at every sign-in |
| `-Stop` | Stops the background copy until you next sign in |
| `-Uninstall` | Stops it and removes it from sign-in |
| `-Keyboard "text"` | Uses only keyboards whose name contains this text |
| `-Mouse "text"` | Moves only mice whose name contains this text |

Without `-Keyboard` or `-Mouse`, it watches every supported keyboard and moves every connected mouse.

## Supported devices

**Mice and trackballs:** models with Easy-Switch that accept Logitech's "change host" command, such as the MX Master, MX Anywhere, MX Vertical, MX Ergo, Lift and M720.

**Keyboards** depend on whether they tell the computer about their Easy-Switch keys. `-Check` shows which kind you have:

| `-Check` says | What happens | Models |
|---|---|---|
| full control | The script switches the mouse, then the keyboard | ERGO K860, K780, K850, Craft, MX Keys |
| reports | The keyboard switches by itself and the script sends the mouse after it | MX Keys Mini, MX Keys S, MX Mechanical, POP Keys |
| not usable | The keyboard keeps its Easy-Switch keys to itself | K380 |

Apart from the K860 and MX Master 2S, the models listed here come from the device dumps published by [Solaar](https://github.com/pwr-Solaar/Solaar), not from testing.

**Connections:** Bluetooth, Unifying receivers and Bolt receivers, in any mix. One slot can use a receiver and another Bluetooth.

### What has been tested

| Setup | Status |
|---|---|
| ERGO K860 + MX Master 2S, Bluetooth, Windows 11 | Real switches worked with the first, Bluetooth-only version. The current version has been dry-run on the same devices. |
| "Reports" keyboards | Simulated devices only. The key press may not reach the computer before the keyboard leaves. |
| Unifying and Bolt receivers | Simulated devices only |

Reports of what works are welcome. Please include the output of `-Check`.

## Good to know

- **Stop it before pairing.** Holding an Easy-Switch key may not start pairing while the script is running. Run it with `-Stop` first.
- **A sleeping mouse stays behind.** If the mouse has disconnected to save power, only the keyboard switches. Use the button under the mouse.
- **Mac, Linux and tablets:** you can switch *to* them, but the script does not run there, so you switch the mouse back by hand.
- **Easy-Switch keys stopped responding?** This can happen if the script is force-closed. Turn the keyboard off and on.
- **Log:** `MouseFollowsKeyboard.log`, in the same folder as the running script, records connections and Easy-Switch presses. It does not record anything you type.

## How it works

Logitech devices accept commands over a protocol called HID++ 2.0. The script uses two of its features:

1. **Special keys (`0x1B04`)** makes the keyboard tell the computer when an Easy-Switch key is pressed. This setting is temporary. It is undone when the script stops cleanly or the keyboard reconnects.
2. **Change host (`0x1814`)** tells a device to move to another slot.

When you press a key, the script sends the mouse to that slot first and then the keyboard. It makes no network connections, and the computers don't need to be on the same network.

## Credits

Protocol details were checked against [Solaar](https://github.com/pwr-Solaar/Solaar) and [logitech-mx-easy-switch-sync](https://github.com/WowSyler/logitech-mx-easy-switch-sync). The idea of letting the keyboard lead is also used by [MouseFollow](https://github.com/DrOeti/MouseFollow).

This project is not affiliated with or endorsed by Logitech.

## License

[MIT](LICENSE)
