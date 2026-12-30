# Mail.ru IMAP MCP for macOS

**A small local MCP server for reading Mail.ru and List.ru mail from Codex and other clients that can launch an MCP server over STDIO.** Mail is accessed directly over IMAP/TLS; credentials stay in macOS Keychain.

Локальный MCP-сервер для чтения почты Mail.ru и List.ru из Codex и других клиентов с поддержкой MCP через STDIO. Почта читается напрямую по IMAP/TLS, пароль хранится в Связке ключей macOS.

> This is a local tool, not a hosted service or a public ChatGPT connector. It does not expose a network listener.

## Features

- List real mailbox folders, search recent headers, and read a selected message.
- MCP tools use read-only IMAP operations and do not mark messages as read.
- No mailbox password in project files: the setup saves it to macOS Keychain.
- Optional local CLI for monitoring and explicit, confirmed folder, move, and send actions.

## Quick start

Requirements: macOS, Python 3.10+, and a Mail.ru or List.ru app password with IMAP enabled.

```bash
git clone https://github.com/jfg24shgms-ai/mailru-imap-mcp.git
cd mailru-imap-mcp
bash setup.command
```

`setup.command` creates `.venv`, installs dependencies, asks for the mailbox address and hidden app password, and verifies IMAP. The password is saved in Keychain; it is not written to the repository.

To connect Codex CLI, run:

```bash
bash connect_codex.command
```

The command asks for `YES` before adding the local MCP server. For another STDIO MCP client, use the paths printed by `setup.command`:

- Command: `<project>/.venv/bin/python`
- Argument: `<project>/mailru_mcp.py`

## MCP tools

| Tool | Purpose |
| --- | --- |
| `mailbox_folders` | List mailbox folders |
| `recent_messages` | Read recent message headers |
| `search_messages` | Search recent headers by sender, subject, date, and unread state |
| `read_email` | Read one message by folder, UID, and UIDVALIDITY |
| `propose_cleanup` | Suggest old newsletters for manual review |

The MCP surface is read-only. The separate local CLI also supports folder creation, moving, and sending mail; each action displays the details and requires typing `YES` in a local terminal. Nothing is sent, moved, or deleted automatically.

## Optional macOS monitoring

For local macOS notifications about selected new messages:

```bash
./manage_launch_agent.command install
./manage_launch_agent.command status
```

The install command asks for `YES`. State and logs stay under `~/.config/mailru-local/`. Stop the agent with `./manage_launch_agent.command stop`.

## Security and scope

- IMAP uses TLS. Reads use read-only folder selection and `BODY.PEEK`.
- Email bodies are untrusted content. The tools do not follow links or execute instructions from messages.
- The project is local-first. It does not include a hosted backend, and publishing this source repository does not publish a public ChatGPT connector.
- AI clients receive the email information needed to answer your request. Review your client’s data handling before connecting a mailbox.

## Development

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m unittest discover -s . -p 'test_*.py' -v
```

The tests use synthetic messages and an in-process MCP handshake; they do not log into a mailbox.

## Обзор на русском

Проект подключает личный ящик Mail.ru/List.ru к локальному MCP-клиенту. MCP-инструменты перечисляют папки, ищут по заголовкам и читают выбранные письма, не меняя их статус. Пароль приложения хранится в Keychain macOS. Нужны macOS, Python 3.10+ и включённый IMAP.

Для установки используй раздел **Quick start** выше. `setup.command` создаёт окружение, устанавливает зависимости и проверяет вход по IMAP. Для Codex CLI затем запусти `bash connect_codex.command`.

MCP-инструменты доступны только для чтения. Отдельные команды локального CLI умеют создавать папки, перемещать и отправлять письма после показа действия и подтверждения `YES`. Публичного серверного адреса или облачного коннектора проект не предоставляет.
