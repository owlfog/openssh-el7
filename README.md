# OpenSSH 10.6p2 для CentOS 7

[![Build RPM and publish yum repo](https://github.com/owlfog/openssh-el7/actions/workflows/pages.yml/badge.svg?branch=main)](https://github.com/owlfog/openssh-el7/actions/workflows/pages.yml)

Сборка для x86_64. OpenSSH 10 устанавливается рядом со штатным OpenSSH.
После запуска служба `sshd10` слушает порт `2222` на всех сетевых интерфейсах.
Штатный `sshd` продолжает работать на порту `22`.

| Пакет | Что входит |
| --- | --- |
| `ssh10` | `ssh`, `scp`, `sftp`, `ssh-keygen` и другие утилиты в `/opt/ssh10/bin` |
| `ssh10-server` | Сервер `/opt/ssh10/sbin/sshd` и служба `sshd10` |

Пакеты используют встроенную `libcrypto` из OpenSSL 3.5.10 и не заменяют
системную OpenSSL. Чтобы обновить встроенную библиотеку, пересоберите RPM.

## Установка из GitHub Pages

Пакеты для CentOS 7 x86_64 доступны через [yum-репозиторий проекта](https://owlfog.github.io/openssh-el7/)
после первой публикации. Для установки сервера нужен штатный пакет `openssh-server`.

Скачайте открытый ключ и сверьте его отпечаток с владельцем репозитория
по независимому каналу.

```bash
curl -fsSLO https://owlfog.github.io/openssh-el7/RPM-GPG-KEY-rosa-khutor
gpg --with-fingerprint RPM-GPG-KEY-rosa-khutor
```

Если отпечаток совпадает, подключите репозиторий и установите оба пакета.

```bash
sudo install -m 0644 RPM-GPG-KEY-rosa-khutor /etc/pki/rpm-gpg/
sudo rpm --import /etc/pki/rpm-gpg/RPM-GPG-KEY-rosa-khutor
sudo curl -fsSL -o /etc/yum.repos.d/rosa-openssh-el7.repo \
  https://owlfog.github.io/openssh-el7/rosa-openssh-el7.repo
sudo yum --disablerepo='*' --enablerepo=rosa-openssh-el7 install ssh10 ssh10-server
```

При первом обращении yum может ещё раз запросить подтверждение ключа
для проверки подписи метаданных.

## Первый запуск

**До запуска проверьте `/etc/ssh10/sshd_config`.**
Обе службы читают `~/.ssh/authorized_keys`, но у каждой свой конфиг.
Перенесите нужные ограничения из `/etc/ssh/sshd_config` в
[конфигурацию нового сервера](packaging/SOURCES/sshd_config).
Локальные блоки `Match` можно разместить в `/etc/ssh10/sshd_config.d/*.conf`.

Проверьте, что порт 2222 свободен. В файрволе разрешите доступ к нему
только с нужных адресов. Установка RPM не меняет правила файрвола.
При включённом SELinux проверьте контексты файлов и разрешение для порта 2222.

Создайте ключи хоста, проверьте конфигурацию и запустите службу.

```bash
gen=/opt/ssh10/bin/ssh-keygen
pq=/etc/ssh10/ssh_host_mldsa44_ed25519_key
rsa=/etc/ssh10/ssh_host_rsa_key

sudo test -e "$pq"  || sudo "$gen" -q -t mldsa44-ed25519 -N '' -f "$pq"
sudo test -e "$rsa" || sudo "$gen" -q -t rsa -b 4096 -N '' -f "$rsa"
sudo "$gen" -lf "$pq.pub"
sudo "$gen" -lf "$rsa.pub"
sudo /opt/ssh10/sbin/sshd -t && sudo systemctl start sshd10
```

### Проверка со своей машины

Оставьте сеанс на порту 22 открытым. В другом терминале подключитесь
к тому же серверу на порту 2222. Замените `user@server` своим логином
и адресом сервера. При первом подключении сверьте отпечаток ключа хоста
с выводом `ssh-keygen` выше.

```bash
ssh -v -p 2222 user@server id
sftp -P 2222 user@server
```

Первая команда выведет имя пользователя и его группы на сервере.
Вторая откроет сеанс SFTP. Для выхода введите `bye`.

Остановить новую службу можно командой `sudo systemctl stop sshd10`.
При обновлении RPM локальные изменения сохраняются. Перед перезапуском
проверьте файлы `.rpmnew` в `/etc/ssh10/`.

## Совместимость

Сервер принимает только [гибридный обмен ключами](https://www.openssh.org/pq.html).
Для подключения клиент должен поддерживать хотя бы один из двух алгоритмов.

- `mlkem768x25519-sha256`
- `sntrup761x25519-sha512@openssh.com`

Ключ хоста и ключ пользователя могут быть разных типов. Для подтверждения
подлинности хоста сервер использует ML-DSA44 + Ed25519 или RSA с SHA-512.
[Клиент из RPM](packaging/SOURCES/ssh_config) по умолчанию требует ML-KEM
и гибридный ключ хоста.

Для входа подходят Ed25519, ECDSA P-256/384/521, RSA от 2048 бит с подписью
`rsa-sha2-512` и `ssh-mldsa44-ed25519`. Вход по паролю и прямой вход
под `root` отключены.

Если все пользователи перешли на гибридные ключи или RSA от 3072 бит,
можно ограничить вход этими двумя вариантами. Для этого замените две строки
в `/etc/ssh10/sshd_config` перед строкой `Include`.

```text
PubkeyAcceptedAlgorithms ssh-mldsa44-ed25519,rsa-sha2-512
RequiredRSASize 3072
```

Примените настройки и проверьте вход в новом сеансе, оставив текущий открытым.

```bash
sudo /opt/ssh10/sbin/sshd -t && sudo systemctl reload sshd10
```

## Сборка

Понадобятся Docker, GNU Make, curl и sha256sum. Сборка и тесты проходят
в контейнерах CentOS 7. Устанавливать компилятор на сервер не нужно.

```bash
make all JOBS=4
```

Можно выполнить каждый шаг отдельно.

| Команда | Результат |
| --- | --- |
| `make rpm` | Проверка [контрольных сумм](packaging/SHA256SUMS), сборка и модульные тесты OpenSSH. Пакеты попадут в `dist/rpms/` и `dist/srpms/` |
| `make smoke` | Установка RPM в чистом контейнере, вход по SSH, передача файла через SFTP, проверка ограничений, переустановка и удаление |
| `make repo` | Локальный yum-репозиторий в `dist/repo/el7/x86_64/` |

## Публикация

Базовая сборка создаёт неподписанные пакеты. Для публикации подписанного
yum-репозитория выберите GitHub Actions в настройках GitHub Pages.

В разделе **Settings → Secrets and variables → Actions** задайте параметры сборки.

| Параметр | Тип | Значение |
| --- | --- | --- |
| `RPM_GPG_PRIVATE_KEY_B64` | Secret | Закрытый ключ подписи GPG в Base64 |
| `RPM_GPG_NAME` | Variable | Имя ключа, по умолчанию `Rosa Khutor RPM Signing` |

Запустите [сборку](.github/workflows/pages.yml) вручную на вкладке **Actions**.
После тестов она подпишет RPM, SRPM и метаданные yum, затем опубликует
репозиторий, открытый ключ и файл `rosa-openssh-el7.repo`.
