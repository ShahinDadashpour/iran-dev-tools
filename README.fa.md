<div dir="rtl">

# ایران دِو تولز پلاس

مجموعه‌ای از اسکریپت‌های مستقل برای دردسرهای روزمره‌ی توسعه روی شبکه‌های ایران: پروکسی، DNS، میرور مخازن سیستم، رجیستری پکیج‌منیجرها، نصب داکر، دسترسی ریموت دسکتاپ و بیلدهای Gradle/Android/Flutter.

برخلاف لیست‌های ثابت میرور، این اسکریپت‌ها سیستم شما را تشخیص می‌دهند، گزینه‌ها را واقعاً تست می‌کنند و خودشان تنظیمات را اعمال می‌کنند.

📖 **[English README](./README.md)**

> این ریپو فورکی از [ShahinDadashpour/iran-dev-tools](https://github.com/ShahinDadashpour/iran-dev-tools) است که با سه ابزار تازه گسترش پیدا کرده: **DNS Doctor**، **Mirror Manager** و **Remote Desktop**.

## شروع سریع

یک منو برای دسترسی به هر ده ابزار — هر کدام را با سطح دسترسی درست اجرا می‌کند (sudo فقط وقتی واقعاً لازم است):

**لینوکس / مک:**
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/run.sh | bash
```

**ویندوز (PowerShell) — برای Proxy Switch، Dev Mirrors، Android Fix و Get که نسخه ویندوز دارند:**
```powershell
irm https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/run.ps1 | iex
```

## چه چیزی به این فورک اضافه شده

| ابزار | چه کاری می‌کند که نسخه اصلی نمی‌کرد |
|---|---|
| **[DNS Doctor](./dns-doctor)** | تست همزمان UDP/53 و TCP/53، شمارش timeout، درصد قابلیت اطمینان، بررسی دسترسی واقعی HTTPS به IP برگشتی، تست اختیاری IPv6، خروجی JSON، اعمال بهترین گزینه با failover — و از همه مهم‌تر تشخیص هایجک شفاف پورت ۵۳ که نتیجه‌ی هر بنچمارک DNS دیگری را بی‌اعتبار می‌کند |
| **[Mirror Manager](./mirror-manager)** | مخازن سیستم برای `apt`، `dnf`/`yum`، `pacman`، `apk` و `zypper` (نسخه اصلی فقط APT داشت)، اعتبارسنجی با فایل متادیتای واقعی همان نسخه‌ی شما، رتبه‌بندی بر اساس زمان پاسخ، اعمال با failover خودکار، به‌علاوه میرورهای رجیستری داکر |
| **[Remote Desktop](./remote-desktop)** | نصب و پیکربندی x11vnc / TigerVNC / GNOME Remote Desktop / KRFB / AnyDesk / RustDesk / DorsaDesk بر اساس نوع واقعی سشن (X11 یا Wayland)، و نصب محیط دسکتاپ وقتی سیستم گرافیک ندارد |

## ابزارها

### [Proxy Switch](./proxy-switcher)
روشن/خاموش کردن پروکسی محلی (v2rayN، Nekoray، Clash و…) برای همه‌ی ابزارهای توسعه در یک جا: متغیرهای شل، git، npm، pip، yarn، VS Code، Gradle، Maven، IDEهای جت‌برینز و اندروید استودیو، SSH، apt/dnf/yum، کلاینت و دیمون داکر، و روی ویندوز NuGet و پروکسی سیستمی. پروکسی را با اسکن پورت‌های رایج و ارسال یک درخواست واقعی تشخیص می‌دهد. بدون نیاز به root.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/proxy-switcher/proxy-switch.sh | bash
```

### [Dev Mirrors](./dev-mirrors)
تنظیم میرور برای npm، Composer، pip، Go و NuGet. بدون root — تنظیمات per-user است. منوی هر ابزار شامل تست دسترسی همه‌ی میرورهایش و بازگشت یک‌دستوری به مخزن رسمی است.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/dev-mirrors/iran-dev-mirrors.sh | bash
```

### [Android Fix](./android-fix)
درست کردن بیلدهای Gradle/Android/Flutter — چون `dl.google.com` و `maven.google.com` آی‌پی‌های ایران را رد می‌کنند و Gradle sync با خطای ۴۰۳ شکست می‌خورد. یک init script در سطح کاربر نصب می‌کند که میرورهای ایرانی/علی‌بابا را جلوتر از همه‌ی پروژه‌ها قرار می‌دهد، بدون دست زدن به فایل‌های پروژه و کاملاً برگشت‌پذیر.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/android-fix/android-fix.sh | bash
```

### [Get](./get)
دانلود آخرین نسخه‌ی ابزارهای رایج توسعه با یک دستور — Node.js، Go، Java/Maven/Gradle، IDEها، مرورگرها، کلاینت‌های دیتابیس و API، اپ‌های پروکسی و ابزارهای خط فرمان. جدیدترین نسخه را از منبع رسمی پیدا می‌کند، دانلود قابل ادامه دارد و در صورت انتشار checksum رسمی آن را بررسی می‌کند. منابعی که آی‌پی ایران را رد می‌کنند علامت‌گذاری شده‌اند. فقط دانلود می‌کند و چیزی نصب نمی‌کند.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/get/get.sh | bash
```

### [Pkg Pack](./pkg-pack)
بسته‌بندی پکیج‌ها روی یک ماشین متصل، برای نصب روی ماشین آفلاین. پکیج‌های APT را با کل درخت وابستگی‌ها و ایمیج‌های داکر را با `docker save`/`load` در یک فایل `.tar.gz` خودکفا بسته‌بندی می‌کند، همراه با manifest از توزیع/نسخه/معماری مبدأ.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/pkg-pack/pkg-pack.sh | bash
```

### [DNS Doctor](./dns-doctor) — جدید در این فورک
عیب‌یابی عمیق DNS: دسترس‌پذیری UDP/53 و TCP/53، تأخیر کوئری، تعداد timeout، درصد قابلیت اطمینان و اینکه آیا IP برگشتی واقعاً روی HTTPS در دسترس است یا نه — چون DNS ضدتحریمی که resolve می‌کند ولی سایت را باز نمی‌کند بی‌فایده است. ۲۸ ارائه‌دهنده را رتبه‌بندی می‌کند، بهترین را با نفر دوم به‌عنوان failover اعمال می‌کند، خروجی JSON می‌دهد و هایجک پورت ۵۳ و جواب‌های fake-ip را تشخیص می‌دهد. تست کردن نیازی به root ندارد.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/dns-doctor/dns-doctor.sh | bash
```

### [Mirror Manager](./mirror-manager) — جدید در این فورک
میرورهای داخلی برای `apt`، `dnf`/`yum`، `pacman`، `apk` و `zypper`، به‌علاوه‌ی میرورهای رجیستری Docker/OCI. سلامت هر میرور را با گرفتن متادیتای واقعی مخزن برای دقیقاً نسخه‌ی شما می‌سنجد، بر اساس زمان پاسخ رتبه‌بندی می‌کند، سریع‌ترین را اعمال می‌کند، با خود پکیج‌منیجر تأیید می‌گیرد و در صورت شکست خودکار failover می‌کند. حدود ۹۰ endpoint تست‌شده؛ هاست‌های مرده‌ی لیست‌های رایج ایرانی عمداً حذف شده‌اند.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/mirror-manager/mirror-manager.sh | sudo bash
```

### [Remote Desktop](./remote-desktop) — جدید در این فورک
دسترسی ریموت که اول وضعیت ماشین را تشخیص می‌دهد: دسکتاپ نصب هست یا نه، X11 یا Wayland، کدام display manager. اگر دسکتاپ وجود داشته باشد همان سشن زنده را بدون تغییر نمایش می‌دهد؛ اگر نداشته باشد فهرستی از محیط‌های دسکتاپ (از XFCE تا GNOME، با حجم) پیشنهاد می‌دهد و اول آن را نصب می‌کند.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/remote-desktop/remote-desktop.sh | sudo bash
```

### [Network Helper](./network-helper)
بنچمارک و تعویض DNS (ضدتحریم، اپراتور، ملی، بین‌المللی)، مدیریت میرورهای APT ایرانی، تست دسترسی واقعی و تفکیک FILTERED از REFUSED.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/network-helper/iran-network-helper.sh | sudo bash
```

### [Docker Installer](./docker-installer)
نصب Docker Engine + Compose + Buildx روی Debian/Ubuntu/CentOS/Fedora، با انتخاب میرور رجیستری ایرانی و تنظیمات اختیاری log rotation و live-restore.

```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/docker-installer/install-docker.sh | sudo bash
```

## پیش‌نیازها

Docker Installer، Network Helper، Mirror Manager و Remote Desktop با `sudo` اجرا می‌شوند. DNS Doctor و Mirror Manager می‌توانند بدون root فقط تست کنند و تنها هنگام اعمال تغییر، دسترسی root می‌گیرند. Pkg Pack فقط لینوکس است. هر اسکریپت خودکفاست — مثل همیشه در مورد `curl | sudo bash`، قبل از اجرا کد را بخوانید.

## مشارکت

میرور از کار افتاده یا DNS بهتری پیدا کردید؟ Issue یا PR باز کنید. فهرست میرورها در آرایه‌های ابتدای هر اسکریپت است — هر مورد یک خط.

## اعتبار

کار اصلی از [شاهین داداش‌پور](https://github.com/ShahinDadashpour) در مخزن [iran-dev-tools](https://github.com/ShahinDadashpour/iran-dev-tools). این فورک ابزارهای DNS Doctor، Mirror Manager و Remote Desktop را اضافه کرده است.

## مجوز

MIT

</div>
