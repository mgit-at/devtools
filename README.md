# mgIT devtools

The shared command line tools of the mgIT team, installed per user with
[mise](https://mise.jdx.dev): Go and Rust toolchains, Kubernetes and cloud CLIs,
Go and Rust developer tools. No root needed, tools follow upstream releases.

- `mgit.toml`: the tool list (a mise config file), copied to
  `~/.config/mise/conf.d/mgit.toml` by `install.sh` on every run
- `install.sh`: installs mise (signature-checked) and the tools
- `mise-release-key.gpg`: the mise release signing key, `24853EC9F655CE80B48E6C3A8B81C9D17413A06D`

## Trust

Every commit on `main` is ssh-signed. `install.sh` only runs on, and only updates
to, commits signed by a key in `~/.ssh/allowed_signers.mgit`. That file comes from
the mgIT ansible repo (`playbooks/localconfig.yml`), never from this repo, so a
compromised GitHub repo cannot make you run its code.

The signatures cover this tool list and the script, not the tools themselves:
those come from upstream releases (checksums and signatures checked by mise where
the projects publish them) and the Go checksum database.

## Install

Needs Linux (x86_64 or arm64), `git`, `curl` and `gpgv`; `build-essential` for
Rust crates without prebuilt binaries.

```sh
git clone https://github.com/mgit-at/devtools.git ~/src/devtools
cd ~/src/devtools
# first install: verify by hand, afterwards install.sh does it
git -c gpg.ssh.allowedSignersFile=$HOME/.ssh/allowed_signers.mgit verify-commit HEAD
./install.sh
```

Then put the mise shims on your PATH, e.g. in `~/.zshenv` (also used by
non-interactive shells and agents):

```sh
path=(~/.local/bin ~/.local/share/mise/shims $path)
```

## Update

```sh
~/src/devtools/install.sh update
```

pulls the repo (signed commits only, fast-forward only), installs new tools and
upgrades all tools, including your personal ones.

## Personal tools and pins

Your own tools go into `~/.config/mise/config.toml`; mise reads it together with
the team list. To hold a broken tool back, pin it there too, e.g.
`helm = "3.19.2"`, and remove the pin once upstream is fixed. Don't edit
`~/.config/mise/conf.d/mgit.toml`: it is a copy of `mgit.toml` that `install.sh`
overwrites on every run.

## Versions per repository

A repository that needs other versions than this list ships its own `mise.toml`;
inside that checkout the shims run its versions, everywhere else the team list
applies. Run `mise trust && mise install` once per checkout. Ansible with Mitogen,
for example:

```toml
[tools]
"pipx:ansible-core" = { version = "2.21.7", uvx_args = "--with mitogen==0.3.55 --with hcloud --with netaddr --with cryptography<51" }
```

mise keeps one install per ansible-core version: two repositories with the same
ansible-core version share it, whatever their `uvx_args` say, and a change to
`uvx_args` alone takes effect only after `mise install -f pipx:ansible-core`.

## Adding a tool

Prefer, in this order: a mise registry name that resolves to `aqua:`
(`mise registry <tool>`), `aqua:owner/repo`, `github:owner/repo`, then `go:` or
`cargo:` (cargo-binstall uses prebuilt binaries when the crate has them). Never
`asdf:` plugins. Commit signed:

```sh
git config gpg.format ssh
git config user.signingkey "key::$(ssh-add -L | head -1)"
git config commit.gpgsign true
```
