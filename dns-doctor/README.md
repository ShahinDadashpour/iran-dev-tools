# DNS Doctor

Deep DNS diagnostics for Iranian networks: it measures every resolver on UDP/53 **and** TCP/53, times each query, checks whether the answer is actually reachable over HTTPS, ranks the providers, applies the winner with the runner-up as failover, and can print the whole thing as JSON.

It also detects the one thing that invalidates every DNS benchmark ever written: **transparent port-53 interception**. If your router or a local proxy answers DNS for you, every resolver looks identical and changing your DNS achieves nothing. DNS Doctor proves it by querying `192.0.2.1` — an address where no resolver exists — and by looking for fake-ip answers in `198.18.0.0/15`.

## Usage

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/dns-doctor/dns-doctor.sh | bash
```

Or download and review first:
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/dns-doctor/dns-doctor.sh -o dns-doctor.sh
bash dns-doctor.sh
```

Testing needs no root. Only *applying* a DNS does, and the script asks for `sudo` itself at that point.

### Non-interactive

```bash
bash dns-doctor.sh --auto                       # test everything, apply the best
bash dns-doctor.sh --json=/tmp/dns.json         # machine-readable report
bash dns-doctor.sh --group antisanction --no-reach
bash dns-doctor.sh --targets "github.com pypi.org"
bash dns-doctor.sh --apply Shecan
bash dns-doctor.sh --restore
bash dns-doctor.sh --list
```

## What it measures, per provider

| Measurement | Why it matters |
|---|---|
| UDP/53 reachable | The basic case. |
| TCP/53 reachable | Some Iranian networks pass UDP and drop TCP; large answers then fail silently. |
| Average query time | Latency, taken from `dig`'s own `Query time`. |
| Resolve success / timeouts | Reliability, not a single lucky query. |
| **HTTPS reachability** | Resolves *and* the returned IP answers over TLS. An anti-sanction DNS that resolves `github.com` to an IP that still refuses you is useless — this is the column that separates a working unblocker from a dead one. |
| IPv6 transport (`--ipv6`) | Only run when the host actually has an IPv6 default route. |

`403` and `451` responses count as **not** unblocked — that is the site rejecting your IP, which is exactly what an anti-sanction DNS is supposed to fix.

## Providers

28 resolvers in four groups:

- **Anti-sanction** — Shecan, Electro, Begzar, Radar, 403 Online, Shelter (both address pairs), Beshkan, NobarCloud, DynX, Bertina, DNS Pro, Parspack Tehran 2/3/11
- **ISP / infrastructure** — Shatel, Pishgaman, Mobin-Net, TCI/Zirsakht (`217.218.127.127`, `217.218.155.155`), TCI alt (`5.200.200.200`), Irancell
- **National** — NIC.IR
- **International** — Cloudflare, Google, Quad9, OpenDNS, UncensoredDNS, Hurricane Electric (with IPv6 addresses where published)

Note on two addresses that circulate in Iranian DNS lists under the wrong name: `208.67.222.222` / `208.67.220.220` are **OpenDNS** (Cisco), not MCI, and `74.82.42.42` is **Hurricane Electric**, not Irancell. They are listed here under their real operators.

## Applying

- On systemd-resolved hosts it writes `DNS=` and, when a runner-up exists, `FallbackDNS=` in `/etc/systemd/resolved.conf`, then restarts the service.
- Otherwise it writes `/etc/resolv.conf` directly.
- If NetworkManager is running it prints the `nmcli` commands that make the change survive a reconnect, because a per-link DHCP DNS can otherwise outrank the global setting.
- Every file is backed up under `~/.iran-dev-tools-backups/dns/` (or `/root/...` when run as root) before it is touched; `--restore` puts it back.

## Requirements

`dig` (dnsutils / bind-utils) — installed automatically when possible — and `curl`.

---

<div dir="rtl">

# دی‌ان‌اس دکتر

ابزار عیب‌یابی عمیق DNS برای شبکه‌های ایران. هر رزالور را هم روی **UDP/53** و هم **TCP/53** تست می‌کند، زمان هر کوئری را اندازه می‌گیرد، بررسی می‌کند که آیا IP برگردانده‌شده واقعاً روی HTTPS در دسترس است یا نه، ارائه‌دهنده‌ها را رتبه‌بندی می‌کند، بهترین را با نفر دوم به‌عنوان failover اعمال می‌کند و می‌تواند خروجی JSON بدهد.

مهم‌تر از همه: **هایجک شدن پورت ۵۳** را تشخیص می‌دهد. اگر مودم/روتر یا یک پروکسی محلی خودش جواب DNS را بدهد، همه‌ی رزالورها یکسان به نظر می‌رسند و عوض کردن DNS هیچ اثری ندارد. ابزار این را با کوئری زدن به `192.0.2.1` (آدرسی که هیچ رزالوری روی آن نیست) و با تشخیص جواب‌های fake-ip در رنج `198.18.0.0/15` اثبات می‌کند.

## اجرا

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/dns-doctor/dns-doctor.sh | bash
```

تست کردن نیازی به root ندارد؛ فقط برای **اعمال** DNS از شما `sudo` می‌خواهد.

### حالت غیرتعاملی

```bash
bash dns-doctor.sh --auto                # تست کامل و اعمال بهترین گزینه
bash dns-doctor.sh --json=/tmp/dns.json  # گزارش JSON برای استفاده برنامه‌نویسی
bash dns-doctor.sh --group antisanction --no-reach
bash dns-doctor.sh --apply Shecan
bash dns-doctor.sh --restore
```

## چه چیزهایی اندازه‌گیری می‌شود

| سنجه | چرا مهم است |
|---|---|
| دسترس‌پذیری UDP/53 | حالت پایه |
| دسترس‌پذیری TCP/53 | بعضی شبکه‌های ایران UDP را رد می‌کنند ولی TCP را می‌بندند؛ پاسخ‌های بزرگ بی‌صدا شکست می‌خورند |
| میانگین زمان پاسخ | تأخیر واقعی، از خروجی خود `dig` |
| موفقیت Resolve و تعداد timeout | قابلیت اطمینان، نه یک کوئری شانسی |
| **دسترسی واقعی HTTPS** | فقط resolve کافی نیست؛ IP برگشتی باید واقعاً جواب بدهد. DNS ضدتحریمی که آدرس می‌دهد ولی سایت همچنان شما را رد می‌کند، بی‌فایده است |
| تست IPv6 با `--ipv6` | فقط وقتی اجرا می‌شود که سیستم واقعاً مسیر پیش‌فرض IPv6 داشته باشد |

پاسخ‌های `403` و `451` به‌عنوان «باز نشده» شمرده می‌شوند، چون دقیقاً همان چیزی است که DNS ضدتحریم باید حل کند.

## فهرست DNSها

۲۸ رزالور در چهار گروه:

- **ضدتحریم** — شکن، الکترو، بگذر، رادار، ۴۰۳، شلتر (هر دو جفت آدرس)، بشکن، نوبرکلاد، DynX، برتینا، DNS Pro، پارس‌پک تهران ۲/۳/۱۱
- **اپراتور و زیرساخت** — شاتل، پیشگامان، مبین‌نت، مخابرات/زیرساخت، `5.200.200.200`، ایرانسل
- **ملی** — NIC.IR
- **بین‌المللی** — کلادفلر، گوگل، Quad9، OpenDNS، UncensoredDNS، Hurricane Electric

نکته: دو آدرسی که در فهرست‌های فارسی معمولاً اشتباه معرفی می‌شوند — `208.67.222.222` و `208.67.220.220` متعلق به **OpenDNS (سیسکو)** هستند نه همراه اول، و `74.82.42.42` متعلق به **Hurricane Electric** است نه ایرانسل. اینجا با نام واقعی خودشان ثبت شده‌اند.

## نحوه اعمال

- روی سیستم‌های `systemd-resolved` مقدار `DNS=` و در صورت وجود گزینه دوم `FallbackDNS=` را در `/etc/systemd/resolved.conf` می‌نویسد و سرویس را ری‌استارت می‌کند.
- در غیر این صورت مستقیم `/etc/resolv.conf` را می‌نویسد.
- اگر NetworkManager فعال باشد، دستور `nmcli` لازم را چاپ می‌کند تا تنظیم بعد از reconnect هم بماند.
- قبل از هر تغییر از فایل‌ها نسخه پشتیبان در `~/.iran-dev-tools-backups/dns/` گرفته می‌شود و `--restore` همه را برمی‌گرداند.

## پیش‌نیاز

`dig` (بسته dnsutils یا bind-utils) که در صورت نبودن به‌صورت خودکار نصب می‌شود، و `curl`.

</div>
