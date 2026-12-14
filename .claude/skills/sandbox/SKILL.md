---
name: sandbox
description: Try an Enchiridion change in a throwaway Arch VM and look at it through screenshots, before it reaches a real machine. Use when a change to the desktop's look or behaviour (Hyprland, Wayle, launcher, lock screen, GTK theming, setup.sh, a new dotfiles package) needs to be seen or tested, or when the user asks to use the sandbox or VM.
---

# Enchiridion sandbox

`sandbox/sandbox.sh` runs this repo's desktop in a headless QEMU/KVM guest. The
checkout is shared into the guest at `~/projects/enchiridion`, so the guest's
stow symlinks point at it and an edit on the host is live in the guest.

## Work in a worktree

The host's own `~/.config` is symlinked into the main checkout, so editing
there changes the real desktop. Make the change in a git worktree and run the
sandbox from that worktree. The script refuses to run from the checkout the
host's `~/.config/hypr` links into.

```bash
git worktree add ../enchiridion-sandbox -b <branch>
cd ../enchiridion-sandbox
```

When the change looks right, commit it on the branch and merge it into the
main checkout. That is the moment it reaches the real desktop.

## Loop

```bash
sandbox/sandbox.sh create                  # once: download, provision (about 20 min)
sandbox/sandbox.sh up --profile desktop    # 3440x1440 at scale 1
sandbox/sandbox.sh shot                    # prints the PNG path; Read it
# edit files in the worktree
sandbox/sandbox.sh hypr reload
sandbox/sandbox.sh shot
sandbox/sandbox.sh down
```

- `create` runs the full package install and AUR builds. Run it in the
  background. It is needed again only when packages change in a way `setup`
  cannot apply, or after `destroy`.
- `up` boots the VM and logs in through the ly greeter by typing the password,
  so the session is the one a real machine gets. It takes about a minute.
- Check every visual change on both profiles: `up --profile desktop` and
  `up --profile laptop` (2256x1504 at scale 1.3333). The profile is fixed at
  boot, so `down` and `up` again to switch.
- `reset` discards everything the guest changed since `create`. Use it when a
  test installed packages or left the guest in an odd state.
- `up --gui` opens a QEMU window, for when the user wants to watch or drive
  the guest by hand.

## Driving the guest

| Need | Command |
|---|---|
| Open an app | `sandbox.sh exec kitty`, `sandbox.sh exec 'rofi -show drun'` |
| Run a command and wait for it | `sandbox.sh run notify-send "Title" "Body"` |
| Reload Hyprland | `sandbox.sh hypr reload` |
| Any hyprctl call | `sandbox.sh hypr clients`, `sandbox.sh hypr layers` |
| Screenshot the session | `sandbox.sh shot [file.png]` |
| Lock the screen | `sandbox.sh exec '~/.config/hypr/lock.py'`, then `shot` |
| Unlock | `sandbox.sh type sandbox`, `sandbox.sh key ret` |
| Press keys | `sandbox.sh key meta_l-ret`, `sandbox.sh key esc` |
| Screenshot the graphical greeter | `sandbox.sh up --no-login`, then `sandbox.sh greeter file.png` (after `sudo bash system/greeter/install.sh` in the guest) |
| Click | `sandbox.sh click 2200 20` (pixel position in a `shot` screenshot) |
| Screenshot the ly greeter | `sandbox.sh up --no-login`, `sandbox.sh console`, then `sandbox.sh login` |
| Shell in the guest | `sandbox.sh ssh [cmd]` |
| Apply new or removed dotfiles | `sandbox.sh setup` |

- Launch GUI programs with `exec`, not `run`. `exec` starts them from
  Hyprland, as a keybind would; `run` goes through SSH and blocks until the
  program exits.
- `shot` uses grim and captures the lock screen too. Wait a second or two
  after opening something before taking it. `console` reads the text console
  and only shows what is on a VT without a graphical session.
- ly and the session share VT 1, so the greeter is only on screen before
  login. `up --no-login` stops there.
- Key names are QEMU qcodes joined with `-`: `ret`, `esc`, `spc`, `tab`,
  `meta_l` (Super), `ctrl`, `alt`, `shift`, `f1`..`f12`, letters and digits.
  Keys are physical: the guest uses the qwerty keybinds unless started with
  `up --kb dvorak`, where `type` and letter keys are remapped by the guest.
- The guest user is `graham`, password `sandbox`, with passwordless sudo.
- Screenshots are full resolution. The desktop profile is 3440 wide, so crop
  with Pillow before reading when a detail matters.

## Limits

- Rendering goes through virgl, so blur and animation are slower than on real
  hardware. Judge appearance from screenshots, not smoothness.
- The guest boots with GRUB from the cloud image, not systemd-boot with LUKS.
  Boot splash, disk unlock and suspend or hibernate are not represented. Test
  the installer with `archiso/build.sh test`.
- There is no fingerprint reader, battery, backlight or Bluetooth, so the
  modules for those show their absent state.
- Git does not work inside the guest's copy of the tree (a worktree's `.git`
  points at a host path). Run git on the host.

State lives in `~/.local/state/enchiridion-sandbox` (image, disks, keys,
`shots/`). `sandbox.sh destroy` removes all of it.
