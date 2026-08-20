# Remote Desktop

Sets up remote access to a Linux machine, and picks the right tool by looking at what the machine actually is — not by guessing.

**If a desktop is already running**, the default is to mirror that exact session: you see what the person at the keyboard sees, and nothing about their desktop changes. **If there is no desktop at all**, it offers a choice of desktop environments — from a light XFCE to a full GNOME — installs the one you pick, and only then configures remote access.

The detail most guides get wrong: **x11vnc cannot capture a Wayland session.** It connects fine and shows a black screen. Ubuntu 22.04+ and Fedora default to Wayland, so this tool checks the session type with `loginctl` first and steers you to GNOME Remote Desktop, KRFB, or RustDesk (PipeWire capture) when Wayland is in charge — or offers to switch the login screen back to Xorg if you specifically want x11vnc or AnyDesk.

## Usage

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/remote-desktop/remote-desktop.sh | sudo bash
```

Or download and review first:
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/remote-desktop/remote-desktop.sh -o remote-desktop.sh
sudo bash remote-desktop.sh
```

### Non-interactive

```bash
bash remote-desktop.sh --detect                       # what is this machine? no changes
bash remote-desktop.sh --status                       # which remote services are up
sudo bash remote-desktop.sh --desktop xfce -y         # install a desktop
sudo bash remote-desktop.sh --install grd --password 'secret'
sudo bash remote-desktop.sh --install rustdesk -y
```

## Remote access tools

| Tool | Shares the live screen? | Works on Wayland? | Port |
|---|---|---|---|
| **x11vnc** | yes, the real X display | no | 5900 |
| **TigerVNC** | no — its own virtual desktop, works headless | n/a | 5901 |
| **GNOME Remote Desktop** (RDP) | yes | **yes** | 3389 |
| **KRFB** (KDE) | yes | yes | 5900 |
| **AnyDesk** | yes | unreliable | 7070 |
| **RustDesk** | yes, via PipeWire | **yes** | 21115-21119 |
| **DorsaDesk** | yes | — | — |

- **GNOME Remote Desktop** is set up completely: a self-signed TLS certificate is generated, the key and certificate are registered, credentials are stored, view-only is turned off, and the user service is enabled. Connect with any RDP client (Remmina, `mstsc.exe`, Microsoft Remote Desktop).
- **RustDesk** is resolved from the GitHub releases API for your CPU and package format (`.deb`, `.rpm`, `.pkg.tar.zst`, AppImage), skipping the legacy `-sciter` build. GitHub release assets are frequently blocked from Iran — turn on a proxy (see the Proxy Switch tool) or paste your own URL/local path when prompted.
- **AnyDesk** is installed from its own APT/YUM repository.
- **DorsaDesk**'s site did not answer from an Iranian connection while this tool was written, so the script probes its known endpoints, and if none answer it asks you for a local `.deb`/`.rpm` or a URL instead of failing silently.

## Desktop environments

Offered when no desktop is found, with the installed size so you can choose sensibly:

| Choice | Size | Notes |
|---|---|---|
| XFCE | ~400 MB | lightest full desktop, X11 — the best match for VNC |
| MATE | ~500 MB | classic layout, X11 |
| LXQt | ~350 MB | very light, Qt, X11 |
| Cinnamon | ~700 MB | modern, X11 |
| KDE Plasma | ~1.2 GB | KRFB built in |
| GNOME | ~1.5 GB | Wayland-first, GNOME Remote Desktop built in |
| Minimal X + Openbox | ~80 MB | just a window manager for VNC |

Package names are resolved per distro (`apt`, `dnf`, `pacman`, `zypper`, `apk`) and the systemd default is switched to `graphical.target` after installing.

## Security

The script opens the relevant port in `ufw`/`firewalld` when one is active, and prints the SSH-tunnel command as the safer alternative:

```bash
ssh -L 3389:localhost:3389 user@your-server
```

Exposing VNC or RDP straight to the internet is a bad idea; forward the port on your router only if you understand the risk, and always set a real password.

---

<div dir="rtl">

# ریموت دسکتاپ

دسترسی از راه دور به یک ماشین لینوکسی را راه‌اندازی می‌کند و ابزار مناسب را با نگاه کردن به **وضعیت واقعی سیستم** انتخاب می‌کند، نه با حدس زدن.

**اگر سیستم از قبل محیط گرافیکی دارد**، حالت پیش‌فرض این است که همان سشن زنده را نمایش دهد: دقیقاً همان تصویری که کاربر پشت سیستم می‌بیند و هیچ چیزی در محیط او تغییر نمی‌کند. **اگر هیچ محیط گرافیکی نصب نباشد**، فهرستی از دسکتاپ‌ها را با حجم تقریبی پیشنهاد می‌دهد تا خودتان انتخاب کنید، آن را نصب می‌کند و بعد سراغ ابزار ریموت می‌رود.

نکته‌ای که بیشتر آموزش‌ها اشتباه می‌گویند: **x11vnc نمی‌تواند سشن Wayland را ضبط کند.** اتصال برقرار می‌شود ولی صفحه سیاه است. اوبونتو ۲۲.۰۴ به بعد و فدورا پیش‌فرض Wayland هستند، بنابراین این ابزار ابتدا نوع سشن را با `loginctl` تشخیص می‌دهد و در حالت Wayland شما را به سمت GNOME Remote Desktop، KRFB یا RustDesk (ضبط از طریق PipeWire) هدایت می‌کند — یا اگر حتماً x11vnc/AnyDesk می‌خواهید، پیشنهاد می‌دهد صفحه ورود را به Xorg برگرداند.

## اجرا

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/remote-desktop/remote-desktop.sh | sudo bash
```

### حالت غیرتعاملی

```bash
bash remote-desktop.sh --detect                # تشخیص وضعیت سیستم بدون هیچ تغییری
bash remote-desktop.sh --status                # وضعیت سرویس‌های ریموت
sudo bash remote-desktop.sh --desktop xfce -y  # نصب محیط دسکتاپ
sudo bash remote-desktop.sh --install grd --password 'رمز'
sudo bash remote-desktop.sh --install rustdesk -y
```

## ابزارهای ریموت

| ابزار | نمایش سشن زنده | پشتیبانی Wayland | پورت |
|---|---|---|---|
| **x11vnc** | بله، همان دیسپلی X | خیر | ۵۹۰۰ |
| **TigerVNC** | خیر — دسکتاپ مجازی مستقل، بدون نیاز به مانیتور | — | ۵۹۰۱ |
| **GNOME Remote Desktop** (RDP) | بله | **بله** | ۳۳۸۹ |
| **KRFB** (KDE) | بله | بله | ۵۹۰۰ |
| **AnyDesk** | بله | ناپایدار | ۷۰۷۰ |
| **RustDesk** | بله، از طریق PipeWire | **بله** | ۲۱۱۱۵ تا ۲۱۱۱۹ |
| **DorsaDesk** | بله | — | — |

- **GNOME Remote Desktop** به‌صورت کامل پیکربندی می‌شود: تولید گواهی TLS خودامضا، ثبت کلید و گواهی، ذخیره نام کاربری و رمز، غیرفعال کردن حالت فقط-مشاهده و فعال‌سازی سرویس کاربر. با هر کلاینت RDP (Remmina، `mstsc.exe`، Microsoft Remote Desktop) وصل شوید.
- **RustDesk** از GitHub Releases متناسب با معماری CPU و فرمت پکیج شما (`.deb`، `.rpm`، `.pkg.tar.zst`، AppImage) پیدا می‌شود و نسخه‌ی قدیمی `-sciter` نادیده گرفته می‌شود. فایل‌های GitHub معمولاً از ایران بسته‌اند؛ پروکسی را روشن کنید یا آدرس/مسیر فایل محلی را وارد کنید.
- **AnyDesk** از مخزن رسمی خودش (APT/YUM) نصب می‌شود.
- **DorsaDesk** هنگام نوشتن این ابزار از اتصال داخل ایران پاسخ نمی‌داد؛ اسکریپت آدرس‌های شناخته‌شده را تست می‌کند و اگر هیچ‌کدام جواب ندهند، از شما مسیر فایل `.deb`/`.rpm` یا یک URL می‌خواهد به‌جای اینکه بی‌صدا شکست بخورد.

## محیط‌های دسکتاپ

وقتی هیچ دسکتاپی پیدا نشود، این فهرست همراه با حجم تقریبی نمایش داده می‌شود:

| گزینه | حجم | توضیح |
|---|---|---|
| XFCE | ~۴۰۰ مگابایت | سبک‌ترین دسکتاپ کامل، X11 — بهترین گزینه برای VNC |
| MATE | ~۵۰۰ مگابایت | چیدمان کلاسیک، X11 |
| LXQt | ~۳۵۰ مگابایت | بسیار سبک، Qt، X11 |
| Cinnamon | ~۷۰۰ مگابایت | مدرن، X11 |
| KDE Plasma | ~۱.۲ گیگابایت | KRFB داخلش هست |
| GNOME | ~۱.۵ گیگابایت | Wayland-first، GNOME Remote Desktop داخلش هست |
| X مینیمال + Openbox | ~۸۰ مگابایت | فقط یک window manager برای VNC |

نام بسته‌ها برای هر توزیع (`apt`، `dnf`، `pacman`، `zypper`، `apk`) جداگانه تعریف شده و بعد از نصب، هدف پیش‌فرض systemd روی `graphical.target` تنظیم می‌شود.

## امنیت

اسکریپت در صورت فعال بودن `ufw` یا `firewalld` پورت لازم را باز می‌کند و در کنارش دستور تونل امن SSH را هم چاپ می‌کند:

```bash
ssh -L 3389:localhost:3389 user@your-server
```

باز کردن مستقیم VNC یا RDP روی اینترنت خطرناک است؛ فقط در صورتی روی روتر پورت‌فوروارد کنید که ریسکش را می‌پذیرید و حتماً رمز واقعی بگذارید.

</div>
