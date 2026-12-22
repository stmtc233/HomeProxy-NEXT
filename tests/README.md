# luci-app-homeproxy tests

Automated checks for the pieces that `sing-box check` cannot validate: the
share-link parsers, the UCI→JSON generators and the LuCI form definitions.

## Running

```sh
tests/run.sh
```

* The **LuCI form snapshots** run locally and only need `node`. They re-render
  the node/client/server views through a mock LuCI runtime and diff the result
  against `tests/snapshots/*.json`.
* The **ucode tests** need `ucode`; the generator cases additionally run
  `sing-box check`, so they need sing-box ≥ 1.14 as well (available on an
  OpenWrt/ImmortalWrt target). When the host running `tests/run.sh` has neither,
  the checkout is copied over ssh to `$HP_TEST_HOST` (default
  `root@192.168.1.1`) and the tests run there:

  ```sh
  HP_TEST_HOST=root@192.168.1.1 tests/run.sh
  HP_TEST_DIR=/tmp/hp-tests      tests/run.sh
  ```

`tests/run.sh` exits non-zero if anything fails. The ucode part can also be run
on its own on a target:

```sh
sh tests/ucode/run.sh "$PWD"
```

### In CI / with Docker

`.github/workflows/test.yml` runs the form snapshots and the whole ucode suite
on every push to `main` and every pull request. The ucode job starts the
ImmortalWrt rootfs image (pinned by digest) with `--privileged` (the fw4 and
kill switch tests need network namespaces), mounts the checkout and the
official static sing-box build into it, and runs `tests/ci/ucode-in-rootfs.sh`.
That script installs the few missing packages, lays out
`/etc/homeproxy/{scripts,resources}` and `/etc/config/homeproxy` the way the
package installs them, and calls `tests/ucode/run.sh`.

The same thing works on any machine with Docker (`/tmp/sing-box` being the
`sing-box` binary from `sing-box-<version>-linux-amd64-musl.tar.gz`; the image
and version are the ones pinned in `test.yml`):

```sh
docker run --rm --privileged \
	-v "$PWD:/src:ro" -v "/tmp/sing-box:/usr/bin/sing-box:ro" \
	-v "/tmp/hp-ucode-tests:/tmp/hp-ucode-tests" \
	immortalwrt/rootfs:x86-64-openwrt-25.12.2 \
	sh /src/tests/ci/ucode-in-rootfs.sh /src
```

## What is covered

| Path | Checks |
| --- | --- |
| `tests/i18n-coverage.py` | Reports how many `po/templates/homeproxy.pot` strings have a non-fuzzy, non-empty `po/zh_Hans/homeproxy.po` translation. Technical tokens that stay as-is are listed in `tests/i18n-ignore.txt`; anything else missing produces a warning annotation (`--warn-below 100` by default) and a job-summary entry. Run by `.github/workflows/i18n.yml` on push/PR and before a release. |
| `tests/luci-form-snapshot.js` | Dumps every option (name, kind, title, description, depends, values, datatype/default/…) of the node, client and server views, including the sub-forms of `SectionValue` options and the client tab modules. Diffs against `tests/snapshots/{node,client,server}.json`, so a refactor that changes a field or its visibility fails. |
| `tests/frontend-subscriptions.js` | Subscriptions are listed by their section (label, else the URL fragment or host) and new ones get a random id; subscription removal (and "remove all nodes") preserves manual nodes and cleans group references. The update button saves the form, commits pending `homeproxy` changes before starting the background run, follows it by its id through `subscription_status` (also an update that was already running), retries transient RPC errors, reloads the page only after a clean run and keeps the dialog open with the reason on a failed subscription, a failed reload or a run that never starts. |
| `tests/ucode/test_empty_groups.sh` | A routing node whose node was deleted and empty subscription groups keep their own outbound tags and block traffic; validates the generated outbounds with sing-box check and a real sing-box process startup. |
| `tests/ucode/test_subscriptions.sh` | Production updater and its rpcd methods with real UCI, file locks and processes, mocked fetch/parser/init script and md5sum-backed hashes: orphan cleanup, a new URL of the same subscription keeping its nodes and groups, a subscription without URL keeping both, the migration of the old URL list (md5 ids, label from the fragment, idempotent), new scalar/list fields on existing nodes, parser output that UCI stores differently (numbers, empty values) not counted as a change, unchanged updates leaving config and service alone, a change reloading (not restarting) the service, failed fetch/exception preservation, the status file (per-subscription counts and errors, no URL token in status or log, a failed reload, a dead run read as interrupted), the direct retry (through `direct-in` only while the client runs, marked `fallback` in the status, no token in its log line, off with `update_fallback_direct` off, everything direct with `update_via_proxy` off), a busy lock leaving the status alone, and `subscription_update` starting the run in the background or reporting the one already running. |
| `tests/frontend-md5.js` | `hp.calcStringMD5()` against Node's `crypto` MD5 over the UTF-8 bytes (ASCII, CJK, emoji, flags, ZWJ sequences, block-boundary lengths). The node names of imported share links are the MD5 of their label, as the backend names subscription nodes. |
| `tests/frontend-status.js` | `hp.getServiceStatus()` / `hp.renderStatus()` through a fake rpc: a running, stopped or unregistered instance gives RUNNING / NOT RUNNING, an rpcd error gives STATUS UNKNOWN instead of NOT RUNNING. |
| `tests/frontend-client-common.js` | The section-backed selects shared by the client tabs (`homeproxy/client/common.js`): fixed choices first, then only the enabled sections (optionally without the row's own section), unset values shown as the option default, stored values shown by label, and the grid select updated after a modal save; the rule grids by routing mode (rules without a mode listed until one is picked, every mode a rule can move to) and rule labels that only need to be unique within their mode; a group member pointing at a deleted subscription named as such instead of its raw id. |
| `tests/frontend-defaults.js` | Every form default in the snapshots that belongs to an option listed in `DEFAULTS` (`homeproxy.uc`) has the same value, so a page never shows one value while the backend falls back to another. |
| `tests/frontend-plugins.js` | The status column of the plugin page (`view/homeproxy/plugins.js`): a plugin file is compared with the last generator run, so a new, edited, disabled or deleted plugin shows up as not applied yet, and an error or a rollback by `sing-box check` is reported per side. |
| `tests/ucode/test_homeproxy_utils.uc` | `executeCommand()` return shape, stderr/exit-code capture, binary detection, a 700 KiB read (the one-shot 512 KiB read used to truncate large subscription lists), `isValidCIDR()` prefix/address validation incl. template-injection input, and a descriptor-leak check (200 calls). |
| `tests/ucode/test_homeproxy_utils_inject.uc` | The failure path of `executeCommand()`: the script stages a copy of `homeproxy.uc` whose `system()` call is replaced by `die()`, then checks that the exception still propagates and that neither descriptor leaks. |
| `tests/ucode/test_wget_flavor.uc` | The `wget --version` probe (`classifyWgetFlavor()`) and the command line `wGETVerbose()` builds from it. `run.sh` points the module at a stub wget and runs the file twice — once answering like GNU wget (expects `-nv`), once like uclient-fetch (expects `-q` and no GNU-only option at all). |
| `tests/ucode/test_wget_verbose_uclient.uc` | Runs `wGETVerbose()` against the target's real `/bin/uclient-fetch` (skipped where it is absent). The request goes to a closed loopback port, so the point is only that uclient-fetch gets past getopt — a GNU-only flag in the command line fails the test. |
| `tests/ucode/test_defaults.sh` | Every `HP_DEFAULT_<OPTION>` in `scripts/defaults.sh` (the fallbacks of `init.d` and `killswitch.sh`) matches the single entry of that option in `DEFAULTS` of `homeproxy.uc` (the fallbacks of the ucode readers). |
| `tests/ucode/test_rpcd_plugins.sh` | The plugin methods of the rpcd object `luci.homeproxy`, run from the real file with its directories moved into a scratch directory: name validation (no path traversal), a syntax error refused before saving, enable/disable as a rename that keeps the content, no overwrite when both copies exist, removal, and the status of the last generator runs. |
| `tests/ucode/test_rpcd_dashboard.sh` | `dashboard_status` / `dashboard_update` of the rpcd object `luci.homeproxy`, run from the real file with its directories moved into a scratch directory: the status `update_resources.sh` wrote is passed on, a download nobody holds the lock of any more reads as interrupted, a broken status file is ignored, and an update starts the script. |
| `tests/ucode/test_update_dashboard.sh` | `update_resources.sh dashboard` with a stub wget serving the archives of `tests/fixtures/dashboard/`: a GitHub archive is unpacked without its top-level directory and made readable for the sing-box user, the same archive is not unpacked again, an archive without a top-level `index.html` or a file that is not a ZIP archive is refused and leaves the served files alone, a failed download is retried directly through `direct-in` and three times at boot, a dangling link to the files of a removed dashboard package is replaced, and each outcome is written to `dashboard.json`. Needs `unzip`. |
| `tests/ucode/test_dashboard_prepare.sh` | The dashboard functions of `init.d/homeproxy`, taken from the real file: under a umask of 077 and with directories left at 0700, the placeholder page, downloaded files and the files bundled with the package all end up readable for the sing-box user. A link left dangling by removed bundled files gives way to the placeholder page. |
| `tests/ucode/test_killswitch.sh` | Renders the kill switch nft script (`scripts/killswitch.sh render`) with and without the china address lists and checks the mainland sets, the private-range exemptions and that invalid lines of a resource list never reach the script. With `nft` present it also validates the script (`nft -c`) and, inside a private network namespace, that `install` starts armed and keeps the armed/disarmed state across a rebuild. |
| `tests/ucode/test_update_resources.sh` | Runs `scripts/update_resources.sh` against a stub `wget` that answers the GitHub API, fails on chosen hosts and logs every URL: the mirrors are tried in order (fastly → gcore → cdn.jsdelivr → raw.githubusercontent.com, the last with its own `<repo>/<sha>/<file>` URL shape), nothing else is fetched once one succeeds, and nothing is installed when all fail. Stub `uci` and `ubus` give the options and whether the client runs: while it runs with `direct-in`, a download (the version check too) failing through the proxy is retried through it before the next mirror, not with `update_fallback_direct` off or without the client, and with `update_via_proxy` off every download goes through it (on the configured `direct_port`). |
| `tests/ucode/test_fw4_names.sh` | Keeps the fw4 chain/set inventory in `scripts/fw4_names.sh` (used by `init.d/homeproxy` to clean up on stop) in sync with the objects declared in `scripts/firewall_post.ut`. |
| `tests/ucode/test_fw4_cleanup.sh` | The fw4 helpers in `scripts/fw4_names.sh` that `init.d/homeproxy` uses to skip a fw4 reload whose snippets did not change and to take the homeproxy objects out in one nft batch: only inventory objects are listed, a partly loaded snippet is not taken for loaded, a chain fw4 still jumps to survives the fallback, and reload-on-blank-snippets plus one batch removes everything. Runs in a network namespace against a stand-in fw4 table (skipped without `nft`/`unshare`). |
| `tests/ucode/test_parse_uri.uc` | Per-scheme assertions on the `parse_uri()` result: anytls, http/https, hysteria, hysteria2/hy2, snell, socks(4/4a/5/5h), shadowsocks (SIP002 base64 + plain + plugin, Shadowrocket), trojan (ws/grpc), tuic, vless (reality/ws/http/httpupgrade), vmess (ws/h2/httpupgrade/grpc) and SIP008 objects, plus the rejection paths (unsupported kcp/quic, no QUIC support, invalid port, unknown scheme). |
| `tests/ucode/test_generators.sh` | Runs `generate_client.uc`/`generate_server.uc` against the UCI fixtures in `tests/fixtures/generators/` inside a scratch directory (the `uci` cursor and `HP_DIR`/`RUN_DIR` are redirected) and validates each result with `sing-box check`. The `client`, `rules`, `tun`, `custom-extras`, `template` and `server` cases are additionally compared byte for byte against the golden snapshots `tests/snapshots/<case>.generated.json` (with the scratch directory normalized out, and the WAN DNS lookup over ubus stubbed so the result does not depend on the host), which is what catches rule-order/DNS-routing/field-emission regressions that `sing-box check` accepts. `rules.uci` sets every match field and every action-specific option of a routing rule and a DNS rule, so its golden locks how each UCI option reaches sing-box. `tun.uci` and `custom-extras.uci` cover the generator branches the others leave out (no `direct-in` with `update_fallback_direct` off, `direct-in` on its own `direct_port` with `update_via_proxy` off, tun/UDP options, WireGuard endpoints, a direct routing node whose override a UDP rule picks up, the global DNS and routing options, routing-node bind/detour/resolver, a selector over a routing node, a node of its own and direct, the dashboard, and several routing modes: each with its own fallback rules, a disabled one whose rules are left out, the mode inline or next to an invert as a logical rule, a rule without match fields, and the evaluate rule of a DNS IP filter). `bypass_cn` is `custom-extras.uci` with `bypass_cn_traffic` on and the default mode Global, which must leave no trace of Global while the other modes stay. `template.uci` is a fresh install with two nodes that `scripts/apply_template.uc seed` fills with the default template before generating; the case then checks that seeding again leaves a config with routing modes alone, that applying the template replaces the routing sections, and that adding it (`apply_template.uc add`) brings back only the missing modes with their rules, leaving out a mode whose name is in use. `migration.uci` is a config from before the modes: seeding must move its rules, default outbound and DNS server into a mode named Custom, make it the default and add the template next to it. `client-sub.uci` checks the members a whole subscription (`sub_<hash>`) and `all-nodes` expand to, in a urltest and a selector, and the include/exclude keywords that narrow them down by node name (an invalid regex skipped, the other members kept, a default left out by them ignored, nothing left blocking the group), and a urltest testing other routing nodes (a disabled one skipped, direct not taken). `custom-selector-loop.uci` has two selectors picking each other and `custom-detour-loop.uci` a urltest testing a routing node whose detour is that urltest: `sing-box check` never starts the outbounds and lets that through, so the generator has to refuse both. `custom-labels.uci` covers the label-based tags of nodes, routing nodes, DNS servers and rule-sets: non-ASCII labels, duplicates and clashes with built-in tags (suffixed ` #2`), the `cfg-<name>-…` fallback for unlabelled sections, verbatim extra rule-set tags, and a single routing node with the label the form fills in going by its node's label (suffixed after the group members that take the same node).  The `plugins-*` cases copy `tests/fixtures/plugins/<mode>/` into the scratch `custom/` directory and let `tests/ucode/check_plugins.uc` compare the output with the golden made without plugins: a rule put in front, `ctx`, a returned copy, a syntax error, an exception rolled back, a disabled and a server-only plugin (`client`), the fallback to the config without plugins when `sing-box check` fails (`fallback`), and `server()` (`server`), plus the `plugins-<kind>.json` status files. |

The ucode tests use the production `homeproxy.uc` (with paths rewritten where
needed), never a hand-kept copy; `validation()` calls the real
`/sbin/validate_data`, which both the target and the CI rootfs provide.

## Adding cases

* New share link → add an `expect_fields(...)` case to `test_parse_uri.uc`.
* New protocol option that reaches the generator → extend the fixtures in
  `tests/fixtures/generators/`, keeping values schema-valid so `sing-box check`
  still passes.
* Intentional LuCI form change → regenerate the snapshots:

  ```sh
  node tests/luci-form-snapshot.js . node   > tests/snapshots/node.json
  node tests/luci-form-snapshot.js . client > tests/snapshots/client.json
  node tests/luci-form-snapshot.js . server > tests/snapshots/server.json
  ```
* Intentional generated-config change → review the diff the failing run
  printed, then copy the normalized output over the golden (it is written to
  `/tmp/hp-ucode-tests/generators/<case>/normalized.json` on the host or in the
  mounted directory of the Docker run above):

  ```sh
  cp /tmp/hp-ucode-tests/generators/client/normalized.json tests/snapshots/client.generated.json
  cp /tmp/hp-ucode-tests/generators/server/normalized.json tests/snapshots/server.generated.json
  ```
