# Mirror Manager

Iranian system-repository mirrors for **every** major package manager — `apt`, `dnf`/`yum`, `pacman`, `apk`, `zypper` — plus Docker/OCI registry mirrors, with a health check that tells you the truth about each mirror before you switch to it.

The difference from a static mirror list: it fetches the **real repository metadata file for your exact release** (`dists/<codename>/Release`, `core.db`, `APKINDEX.tar.gz`, `repomd.xml`) rather than the mirror's home page. A mirror whose web server is up but that never synced your release is reported as *"no `<codename>`"*, not as a working mirror. Then it ranks by measured response time, applies the fastest, runs the package manager's own update to prove it works, and **falls over to the next mirror automatically** if that fails.

## Usage

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/mirror-manager/mirror-manager.sh | sudo bash
```

Or download and review first:
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/mirror-manager/mirror-manager.sh -o mirror-manager.sh
sudo bash mirror-manager.sh
```

### Non-interactive

```bash
bash mirror-manager.sh --check              # health table only, no root needed
sudo bash mirror-manager.sh --auto -y       # apply the fastest, verify, fail over
sudo bash mirror-manager.sh --docker        # Docker registry mirrors
bash mirror-manager.sh --docker-check       # registry health only
bash mirror-manager.sh --json=/tmp/m.json   # machine-readable report
sudo bash mirror-manager.sh --restore       # back to the previous config
sudo bash mirror-manager.sh --official      # back to the upstream archive
bash mirror-manager.sh --list               # the whole catalog
```

## Coverage

| Family | Package manager | Repos handled |
|---|---|---|
| Ubuntu / Pop / Zorin / elementary / Mint | `apt` | main + updates + backports + security |
| Debian / Raspbian | `apt` | main + updates + security |
| Kali | `apt` | kali-rolling |
| Arch / EndeavourOS | `pacman` | mirrorlist, ranked, native failover |
| Manjaro | `pacman` | stable branch |
| Alpine | `apk` | main + community, with fallback lines |
| Rocky / AlmaLinux / CentOS / CentOS Stream / Fedora | `dnf`/`yum` | mirrorlist/metalink disabled, `baseurl` pinned |
| EPEL | `dnf`/`yum` | separate catalog |
| openSUSE Leap | `zypper` | oss + update |
| Docker / OCI | daemon config | `registry-mirrors` in `/etc/docker/daemon.json` |

## Mirrors

Roughly 90 repository endpoints across **ArvanCloud, Parspack (abrha), Kargadan, Runflare, Liara, MobinHost, IranServer, Amin IDC, Pardisco, IUT Isfahan, ITO, Chabokan, Sindad, Pishgaman, LinuxMirrors, Petiak, Shatel, Faraso** and the Iranian Ubuntu archive.

Every entry was verified against live repository metadata from an Iranian connection while writing this tool. Endpoints that only served a landing page, or that 404'd on the metadata path, were **left out on purpose** — several widely-copied Iranian mirror lists still contain hosts that have not resolved for years. If a mirror later dies, the health check flags it rather than the script silently breaking your `apt update`.

Docker registry mirrors: MobinHost, Runflare, ArvanCloud, Docker.ir, Focker, HamDocker, IranServer. A `401` on `/v2/` counts as healthy — that is a real registry asking you to authenticate.

## Safety

- Every file it rewrites is copied to `~/.iran-dev-tools-backups/mirrors/` (or `/root/...` under sudo) with a timestamp first.
- `--restore` returns the previous state; `--official` returns to the upstream archive.
- `/etc/docker/daemon.json` is merged with `python3` when present, so your other daemon settings survive.
- The APT and Docker paths are tested end to end on Ubuntu 26.04. The `dnf`/`zypper` paths follow the documented layout for those distros but have not been run on a live RHEL-family or SUSE box — review `/etc/yum.repos.d/*.repo` after applying, and use `--restore` if something looks wrong.

---

<div dir="rtl">

# مدیر میرور

میرورهای داخلی ایران برای **همه‌ی** پکیج‌منیجرهای اصلی — `apt`، `dnf`/`yum`، `pacman`، `apk`، `zypper` — به‌علاوه‌ی میرورهای رجیستری Docker، همراه با یک Health Check که قبل از سوییچ، واقعیت هر میرور را به شما می‌گوید.

تفاوت با یک لیست ثابت میرور: این ابزار **فایل متادیتای واقعی مخزن برای دقیقاً همان نسخه‌ای که دارید** را می‌گیرد (`dists/<codename>/Release`، `core.db`، `APKINDEX.tar.gz`، `repomd.xml`) نه صفحه‌ی اصلی سایت میرور را. میروری که وب‌سرورش بالا است ولی نسخه‌ی شما را sync نکرده، با برچسب «no `<codename>`» گزارش می‌شود، نه به‌عنوان میرور سالم. بعد بر اساس زمان پاسخ واقعی رتبه‌بندی می‌کند، سریع‌ترین را اعمال می‌کند، با اجرای update خود پکیج‌منیجر صحتش را ثابت می‌کند و اگر شکست خورد **به‌صورت خودکار به میرور بعدی failover می‌کند**.

## اجرا

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/mirror-manager/mirror-manager.sh | sudo bash
```

### حالت غیرتعاملی

```bash
bash mirror-manager.sh --check              # فقط جدول سلامت، بدون نیاز به root
sudo bash mirror-manager.sh --auto -y       # اعمال سریع‌ترین + تأیید + failover
sudo bash mirror-manager.sh --docker        # میرور رجیستری داکر
bash mirror-manager.sh --docker-check       # فقط تست سلامت رجیستری‌ها
bash mirror-manager.sh --json=/tmp/m.json   # گزارش JSON
sudo bash mirror-manager.sh --restore       # بازگشت به تنظیمات قبلی
sudo bash mirror-manager.sh --official      # بازگشت به مخزن رسمی
```

## پوشش

| خانواده | پکیج‌منیجر | مخازن |
|---|---|---|
| اوبونتو / Pop / Zorin / Mint | `apt` | main + updates + backports + security |
| دبیان / Raspbian | `apt` | main + updates + security |
| کالی | `apt` | kali-rolling |
| آرچ / EndeavourOS | `pacman` | mirrorlist مرتب‌شده با failover بومی |
| منجارو | `pacman` | شاخه stable |
| آلپاین | `apk` | main + community همراه با خطوط پشتیبان |
| راکی / آلما / سنت‌اواس / استریم / فدورا | `dnf`/`yum` | غیرفعال کردن mirrorlist و پین کردن `baseurl` |
| EPEL | `dnf`/`yum` | کاتالوگ مستقل |
| اوپن‌سوزه Leap | `zypper` | oss + update |
| داکر / OCI | تنظیم دیمون | `registry-mirrors` در `/etc/docker/daemon.json` |

## میرورها

حدود ۹۰ endpoint از **آروان‌کلاد، پارس‌پک (abrha)، کارگادان، رانفلر، لیارا، مبین‌هاست، ایران‌سرور، امین دیتاسنتر، پردیس‌کو، دانشگاه صنعتی اصفهان، سازمان فناوری اطلاعات (ITO)، چابکان، سیندad، پیشگامان، LinuxMirrors، پتیاک، شاتل، فراسو** و آرشیو ایرانی اوبونتو.

همه‌ی این آدرس‌ها هنگام نوشتن ابزار، از یک اتصال داخل ایران و با گرفتن متادیتای واقعی مخزن تست شده‌اند. آدرس‌هایی که فقط صفحه‌ی خانه را نشان می‌دادند یا روی مسیر متادیتا خطای ۴۰۴ می‌دادند **عمداً حذف شده‌اند** — بسیاری از لیست‌های پرتکرار میرورهای ایرانی هنوز شامل هاست‌هایی هستند که سال‌هاست resolve نمی‌شوند.

میرورهای رجیستری داکر: مبین‌هاست، رانفلر، آروان‌کلاد، Docker.ir، Focker، HamDocker، ایران‌سرور. پاسخ `401` روی `/v2/` سالم محسوب می‌شود، چون رفتار طبیعی یک رجیستری واقعی است.

## ایمنی

- قبل از هر بازنویسی، از فایل با برچسب زمان در `~/.iran-dev-tools-backups/mirrors/` نسخه پشتیبان گرفته می‌شود.
- `--restore` وضعیت قبلی و `--official` مخزن رسمی را برمی‌گرداند.
- فایل `/etc/docker/daemon.json` در صورت وجود `python3` به‌صورت merge به‌روزرسانی می‌شود تا بقیه‌ی تنظیمات دیمون از بین نرود.
- مسیرهای APT و Docker به‌صورت کامل روی Ubuntu 26.04 تست شده‌اند. مسیرهای `dnf` و `zypper` مطابق ساختار مستند همان توزیع‌ها نوشته شده‌اند اما روی سیستم زنده RHEL/SUSE اجرا نشده‌اند؛ بعد از اعمال، فایل‌های `/etc/yum.repos.d/*.repo` را بررسی کنید و در صورت مشکل از `--restore` استفاده کنید.

</div>
