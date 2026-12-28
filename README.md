# EnvLedger

[![CI](https://github.com/aynayn712/envledger/actions/workflows/ci.yml/badge.svg)](https://github.com/aynayn712/envledger/actions/workflows/ci.yml) · [Mooncakes](https://mooncakes.io/docs/aynayn712/envledger) · [MIT](LICENSE)

EnvLedger 检查滚动部署中的所有在役版本能否共用一份 dotenv 配置。它读取各版本的环境变量契约。有共同解时生成可交给各版本校验的合成样例。发生冲突时指出具体变量和造成冲突的版本组合。检查在本地执行，诊断省略原始配置值。

[按 0.2.0 申报书复现三个场景](#proposal)

## 一键演示：从冲突到可用配置

安装 [MoonBit](https://www.moonbitlang.com/download/)（moonc 1.0.0-rc3 或更高）和 [Node.js 22+](https://nodejs.org/)。在仓库或解压后的源码包根目录运行：

```sh
node examples/demo.mjs
```

脚本自动构建 CLI，用仓库中的合成数据检查 A、B、C。前三行显示两两可用的消息格式。第四行指出三个版本同时运行时的冲突。最后两行展示分阶段生成的配置，每份都经过对应两个版本的实际校验：

```text
Verified A + B: JOB_EVENT_FORMAT="msgpack"
Verified B + C: JOB_EVENT_FORMAT="cbor"
```

演示成功时退出码为 `0`。中间的冲突是预期结果。脚本结束时自动清理临时配置。

## 复现三个版本同时部署的冲突

三个版本的任务消费者各支持两种消息格式。任意两个版本都有一种共同格式，但三个版本一起运行时，没有一种格式能被全部接受。

| 版本 | `JOB_EVENT_FORMAT` 支持值 |
| --- | --- |
| A | `json`、`msgpack` |
| B | `msgpack`、`cbor` |
| C | `json`、`cbor` |

手动复现时，在仓库根目录运行以下命令。

```sh
moon build --target js --release
node _build/js/release/build/cmd/envledger/envledger.js rollout examples/fleet/a.json examples/fleet/b.json examples/fleet/c.json examples/fleet/observer.json
node _build/js/release/build/cmd/envledger/envledger.js fixture examples/fleet/a.json examples/fleet/b.json examples/fleet/observer.json
```

第一条检查命令退出码为 `1`，报告 `disjoint_rules JOB_EVENT_FORMAT: No value satisfies versions 1, 2, 3`。位置按参数顺序从 `1` 计数。第四份契约接受任意非空文本，因此没有出现在冲突组合中。第二条命令生成 `JOB_EVENT_FORMAT="msgpack"` 并以 `0` 退出。

## 把冲突变成分步升级计划

上线顺序固定为 A、B、C 时，先让 A 和 B 使用共同支持的格式。等 A 下线、集群只运行 B 后，再切换到 B 和 C 都接受的格式，最后启动 C。一次命令可算出所需的最少配置阶段。

```sh
node _build/js/release/build/cmd/envledger/envledger.js --json schedule examples/fleet/a.json examples/fleet/b.json examples/fleet/c.json
```

```json
{"windows":[{"first":1,"last":2},{"first":2,"last":3}],"blockers":[]}
```

版本编号按输入顺序从 1 开始，区间包含两端。下面的命令为每一段生成样例。第一个样例取 `msgpack`，第二个取 `cbor`。每份样例均可用 `check` 向对应的两个版本验证。

```sh
node _build/js/release/build/cmd/envledger/envledger.js fixture examples/fleet/a.json examples/fleet/b.json
node _build/js/release/build/cmd/envledger/envledger.js fixture examples/fleet/b.json examples/fleet/c.json
```

求解器按输入顺序尽量延长当前区间。加入新版只会增加限制，下一段从当前区间的最后一个版本开始，保证交接时有一个版本可接受两份样例。任何相邻两版都无法共用配置时，工具返回阻塞点和退出码 `1`，并撤回部分方案。计划假设可以在交接时切换配置并重载服务。消费者实际读写的数据格式、跨字段约束和线上业务行为需要应用层另行验证。

<a id="proposal"></a>

## 复现 0.2.0 申报书的三个场景（适用 0.3.3）

安装 [MoonBit](https://www.moonbitlang.com/download/) 和 [Node.js 22+](https://nodejs.org/)，在仓库根目录构建一次。以下命令逐行运行。场景一和场景三的最后一条命令预期以 `1` 退出，表示成功检出问题。

```sh
moon build --target js --release
```

### 1. 部署前检查配置

```sh
node _build/js/release/build/cmd/envledger/envledger.js check examples/contract.json examples/broken.env.sample
```

应报告 5 项。第 1 行 `APP_MODE` 不在枚举中，第 2 行 `HTTP_PORT` 越界，第 3 行 `HTTP_P0RT` 拼写错误，第 5 行 `LOG_JSON` 重复赋值。缺失的 `DATABASE_URL` 在文件中没有对应行号。报告省略原始值。

### 2. 为升级生成过渡配置

用 `transition-contract.json` 将端口下限从 1 提高到 1024。以下命令会在构建目录写入或覆盖 `_build/shared.env`。

```sh
node _build/js/release/build/cmd/envledger/envledger.js fixture examples/contract.json examples/transition-contract.json > _build/shared.env
node _build/js/release/build/cmd/envledger/envledger.js check examples/contract.json _build/shared.env
node _build/js/release/build/cmd/envledger/envledger.js check examples/transition-contract.json _build/shared.env
```

生成的文件包含 `HTTP_PORT="1024"`，两次检查均输出 `No findings.`，退出码均为 `0`。`next-contract.json` 是另一个示例，它强制要求旧版拒绝的 `SERVICE_REGION`。

### 3. 发现两两检查遗漏的冲突

```sh
node _build/js/release/build/cmd/envledger/envledger.js rollout examples/fleet/a.json examples/fleet/b.json
node _build/js/release/build/cmd/envledger/envledger.js rollout examples/fleet/b.json examples/fleet/c.json
node _build/js/release/build/cmd/envledger/envledger.js rollout examples/fleet/c.json examples/fleet/a.json
node _build/js/release/build/cmd/envledger/envledger.js rollout examples/fleet/a.json examples/fleet/b.json examples/fleet/c.json
```

前三次均输出 `No findings.`，共同格式依次为 `msgpack`、`cbor`、`json`。最后一次输出 `disjoint_rules JOB_EVENT_FORMAT: No value satisfies versions 1, 2, 3`。

## 其他校验示例
构建后，可直接校验一份配置文件。

```sh
node _build/js/release/build/cmd/envledger/envledger.js check examples/contract.json examples/staging.env.sample
```

通过时输出 `No findings.`。仓库也公开了故意出错的样例和一次不兼容的变更。

```sh
node _build/js/release/build/cmd/envledger/envledger.js --json check examples/contract.json examples/broken.env.sample
node _build/js/release/build/cmd/envledger/envledger.js diff examples/contract.json examples/next-contract.json
```

| 命令 | 用途 |
| --- | --- |
| `check CONTRACT INPUT` | 检查一个 dotenv 文件，定位格式错误和声明差异 |
| `diff BEFORE AFTER` | 检查版本间删键、必填变化、类型变化、整数范围收窄和枚举选项减少 |
| `rollout FIRST SECOND [MORE ...]` | 检查所有在役版本是否能共享一份配置 |
| `fixture FIRST SECOND [MORE ...]` | 将所有版本都接受的合成 dotenv 写到标准输出 |
| `schedule FIRST SECOND [MORE ...]` | 按指定版本顺序寻找配置阶段最少的升级方案 |
| `--json` | 放在检查命令前，输出诊断数组。`schedule` 输出含 windows 和 blockers 的对象 |

退出码 `0` 表示检查通过，`1` 表示有诊断，`2` 表示文件读取、契约解析或参数错误。错误说明写到标准错误。

## 契约

```json
{
  "version": 1,
  "variables": {
    "HTTP_PORT": { "type": "integer", "required": true, "min": "1", "max": "65535" },
    "LOG_JSON": { "type": "boolean" },
    "MODE": { "type": "choice", "choices": ["staging", "production"] }
  }
}
```

变量名遵循 `[A-Za-z_][A-Za-z0-9_]*`。每个规则包含必需的 `type` 和可选的 `required`，默认允许缺省。支持非空文本、严格的 `true` / `false`、有符号 64 位整数和字符串枚举。用十进制字符串表示上下界，避免 JSON 数字转换时丢失 64 位精度。变量集是封闭的，未声明的键会触发诊断。

dotenv 输入采用单行 `KEY=VALUE`，支持可选的 `export`、BOM、LF、CRLF、注释和单引号或双引号。双引号中可使用 `\n`、`\r`、`\t`、`\"` 和 `\\`。未加引号的 `#` 在值开头或前面有空白时表示注释。项目范围限于静态 dotenv 文件，变量展开、Shell 求值和多文件叠加交由调用方处理。

## MoonBit 库

复现申报场景时，在使用方项目中运行 `moon add aynayn712/envledger@0.3.3`。在 `moon.pkg` 的 import 块加入 `"aynayn712/envledger" @ledger,`，然后使用如下示例。

```mbt
test "shared deployment" {
  let old_text =
    #|{"version":1,"variables":{"PORT":{"type":"integer","min":"8000","required":true}}}
  let new_text =
    #|{"version":1,"variables":{"PORT":{"type":"integer","max":"8100","required":true}}}
  let first = @ledger.parse_contract(old_text)
  let second = @ledger.parse_contract(new_text)
  let shared = @ledger.plan_rollout(first, second).fixture.unwrap()
  assert_true(@ledger.audit(first, shared).is_empty())
  assert_true(@ledger.audit(second, shared).is_empty())
}
```

`plan_deployment` 接受按发布顺序排列的契约，返回各阶段的首尾版本和阻塞原因。若所有在役版本必须同时在线，请用 `plan_rollout_group` 验证整组是否有共同配置。`diff` 对类型改变采取保守策略，即使新类型更宽松，也提示复核。

核心接受字符串，CLI 负责文件读取和退出码。用 `parse_contract` 构建契约后，调用 `audit`、`breaking_changes`、`plan_rollout` 或 `plan_rollout_group`。求解时取所有版本必填键的并集，逐键求约束交集。整数按闭区间求交，布尔或枚举使用有限候选值筛选。各版均可选的变量可以省略。

变量无解时，工具逐一尝试移除版本，保留仍足以造成冲突的一组版本。报告中的任一版本去掉后，该变量在剩余组合中就有解或可以被省略。不同输入顺序可能得到另一组不可再缩小的冲突。规则按变量独立定义，检查结果适用于声明的 dotenv 规则，生产凭据和跨字段业务逻辑由应用自行校验。

库在 JS 和 Wasm GC 上执行，命令行入口使用 Node.js。测试对三个版本的 343 种有限枚举组合逐一穷举，与求解器结果比对，并验证每份生成的样例。

```sh
moon check --target js --deny-warn
moon test --target js
moon test --target wasm-gc
node --test tests/cli.test.mjs
```

CLI 集成测试需要先运行快速开始中的构建命令。测试还覆盖 2,401 种四版本枚举组合。独立的动态规划基准遍历所有连续区间，直接校验候选值，与升级计划逐一核对可行性和最少阶段数。

## 复现环境与边界

0.3.3 在 Windows 上使用 MoonBit 1.0.0-rc3 和 Node.js 24.24.0 验证，每次推送和拉取请求都在 Linux 和 Windows 上使用 Node.js 22 执行检查、构建、演示和测试。需要单独验证 macOS 时，在 [GitHub Actions](https://github.com/aynayn712/envledger/actions/workflows/ci.yml) 选择 Run workflow，使用 macos-15 或 macos-26（Apple Silicon）。核心逻辑只依赖 MoonBit 标准库。诊断包含变量名称。`fixture` 会输出契约中允许的枚举字面量，请使用合成数据编写演示契约。

## 实现与许可证

EnvLedger 采用 MIT 许可证，开发中使用了 Codex 辅助实现、测试和文档。MoonBit 生态已有 [EnvGuard-MBT](https://github.com/a2501016289-afk/envguard-mbt) 对照 `.env.example` 审计实际配置，[ConfigScope](https://github.com/Noverberrain/ConfigScope) 对比配置快照并校验消费者约束，[ComposeEnvAudit](https://github.com/cn-cheems/compose-env-audit) 检查 Compose 环境绑定。[EvoWitness](https://github.com/CJR-ai-nb/evowitness) 生成一版接受、另一版拒绝的 JSON 反例。[MoonContract](https://mooncakes.io/docs/JingLan0v0/contract%400.1.6) 对给定的 JSON 记录演练显式迁移。EnvLedger 的核心场景是多个在役版本共享同一份 dotenv，交付物是共同可用的合成配置，或足以解释无解的版本组合。
