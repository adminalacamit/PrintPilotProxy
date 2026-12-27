<div align="center">

# 🖨️ PrintPilotProxy

**A secure forward HTTP CONNECT proxy for PrintPilot clients on restricted networks**

[![Release](https://img.shields.io/github/v/release/adminalacamit/PrintPilotProxy?style=flat-square)](https://github.com/adminalacamit/PrintPilotProxy/releases/latest)
[![Docker](https://img.shields.io/docker/v/adminalacamit/printpilot-proxy?style=flat-square&logo=docker&logoColor=white&label=docker&sort=semver)](https://hub.docker.com/r/adminalacamit/printpilot-proxy)
[![.NET 10](https://img.shields.io/badge/.NET-10%20LTS-512BD4?style=flat-square&logo=dotnet&logoColor=white)](https://dotnet.microsoft.com/)
![Platforms](https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20macOS-555?style=flat-square)
[![License: MIT](https://img.shields.io/badge/license-MIT-green?style=flat-square)](LICENSE)

[Why?](#-why-printpilotproxy) · [Features](#-features) · [Quick Start](#-quick-start) · [Docker](#-run-with-docker) · [Configuration](#%EF%B8%8F-configuration) · [Build](#%EF%B8%8F-building-from-source)

</div>

PrintPilotProxy lets PrintPilot clients communicate over restricted networks. It tunnels traffic through firewalls while providing granular access control, security auditing and monitoring.

## 💡 Why PrintPilotProxy?

In highly secured environments, such as hospitals or financial institutions, firewall rules often stop print clients from connecting directly to external mail/SMTP servers. PrintPilotProxy solves this by acting as a secure intermediary.

```mermaid
graph LR
    subgraph LAN["Restricted Local Network (LAN)"]
        PC1["Print Client 1"]
        PC2["Print Client 2"]
        Proxy["PrintPilotProxy<br/>(TCP 3128 / UDP 37421)"]

        PC1 -.->|1. Discovery Broadcast<br/>UDP 37421| Proxy
        PC1 -->|2. HTTP CONNECT<br/>TCP 3128| Proxy
        PC2 -->|HTTP CONNECT<br/>TCP 3128| Proxy
    end

    subgraph Perimeter["Perimeter / Edge"]
        FW["Firewall"]
    end

    subgraph External["External Network"]
        SMTP["SMTP Server<br/>(Mail Server / Relay)"]
    end

    Proxy -->|Forward / Tunnel| FW
    FW --> SMTP

    PC1 -.->|Direct Access Blocked ✕| FW
    style Proxy fill:#2563eb,stroke:#1e40af,color:#fff
    style FW fill:#fee2e2,stroke:#dc2626,color:#7f1d1d,stroke-dasharray: 5 5
```

## ✨ Features

| | Feature | What you get |
|:-:|---|---|
| 🔀 | **Forward HTTP/HTTPS proxy** | Tunnels traffic using `CONNECT`, without decrypting it |
| 🛡️ | **Client access control** | Restrict access by IP address or CIDR range |
| 🎯 | **Destination port restrictions** | Allow connections to required ports only (e.g. 80, 443) |
| ⚙️ | **Background service** | Windows Service, systemd unit on Linux, launchd daemon on macOS |
| 🖥️ | **Desktop management** | WPF in the Windows installer, Avalonia for Windows, Linux and macOS, in 13 languages |
| ⌨️ | **Command-line management** | Scriptable, English help and `--json` output ([CLI guide](docs/CLI.md)) |
| 🔍 | **Security audits** | Automated checks that your configuration is secure |

## 🧩 Supported Platforms

| Platform | Architectures | Service & CLI | Desktop app | Guide |
|---|---|---|---|---|
| **Windows** | x64 | Windows Service | WPF (Avalonia can also be run from source) | |
| **Linux** | x64, arm64 | systemd | Avalonia, optional archive (X11 or XWayland) | [Linux](docs/LINUX.md) |
| **macOS** | Intel, Apple Silicon | launchd | Avalonia, optional `.app` bundle | [macOS](docs/LINUX.md#macos) |
| **Docker** | amd64, arm64 | Non-root container | CLI only, persistent `/data` volume | [Docker](docs/DOCKER.md) |

> [!NOTE]
> **macOS:** release 1.3.0 has no macOS download, so [build the archive](docs/LINUX.md#building-the-archives) with `deploy/pack-unix.ps1`. The service (launchd), Gatekeeper and the desktop UI have not yet been verified on a real Mac.

## 🚀 Quick Start

From nothing installed to PrintPilot using the proxy:

1. **Install** PrintPilotProxy on your proxy server ([latest release](https://github.com/adminalacamit/PrintPilotProxy/releases/latest)).
2. **Open** the PrintPilotProxy Management application.
3. **Select** the network interface the proxy should bind to.
4. **Check** the port (default `3128`).
5. **Apply** the changes and **start** the proxy service.
6. **Configure** your PrintPilot client with the proxy server's IP and port, or let it find the proxy through LAN auto-discovery (UDP `37421`).

> [!IMPORTANT]
> New installations accept **all clients** (`AllowAll` mode). To limit access, switch to `AllowList` and add the IP address of each PrintPilot PC to the Allowed Clients list.

## 🐳 Run with Docker

The image is on Docker Hub as [`adminalacamit/printpilot-proxy`](https://hub.docker.com/r/adminalacamit/printpilot-proxy). On a Linux server:

```sh
docker run -d --name printpilotproxy --restart unless-stopped \
  --network host \
  -v printpilotproxy-data:/data \
  adminalacamit/printpilot-proxy:1.3.0
```

> [!TIP]
> `1.3.0` is a fixed version and is recommended for servers. To always get the newest release, use `adminalacamit/printpilot-proxy:latest`.

> [!WARNING]
> Before you start it, allow inbound TCP `3128` and UDP `37421` in the host firewall **from your client network only**.

For Docker Desktop, Docker Compose and managing the container, see the [Docker guide](docs/DOCKER.md).

## 🗂️ Configuration

The local desktop app and CLI use the same service configuration:

| Platform | Configuration file |
|---|---|
| Windows | `C:\ProgramData\PrintPilotProxy\config.json` |
| Linux | `/etc/printpilotproxy/config.json` |
| macOS | `/Library/Application Support/PrintPilotProxy/config.json` |

<details>
<summary><b>Headless Linux server</b></summary>

<br>

Run the installer from the release archive, then add a client and check the status:

```sh
sudo ./install.sh
printpilotproxy clients add <client-ip>
printpilotproxy status
```

See the [full walkthrough](docs/LINUX.md#headless-linux-server-walkthrough).

</details>

<details>
<summary><b>Proxy engine</b></summary>

<br>

PrintPilotProxy uses the **Unobtanium Web Proxy** engine, chosen for its native .NET API, robust connection handling and lightweight footprint. TLS interception is disabled. See [Architecture](docs/ARCHITECTURE.md) and [Security](docs/SECURITY.md).

</details>

## 🛠️ Building from Source

Clone the repository, then:

```sh
dotnet build PrintPilotProxy.sln
dotnet test PrintPilotProxy.sln
```

> [!NOTE]
> Always name `PrintPilotProxy.sln` to prevent the MSBuild `MSB1011` ambiguity between `.sln` and `.slnx` files.

## 🤝 Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for details on how to contribute.

## 📄 License

Licensed under the [MIT License](LICENSE). See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for third-party dependencies.
