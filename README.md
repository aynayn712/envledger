# EnvLedger

EnvLedger 检查滚动部署时的新旧版本能否共享同一份 dotenv 配置。它比较两份强类型环境变量契约，定位使两版无法共存的字段。如果存在共同解，它可以生成一份合成样例，并用两版契约分别验证。检查在本地执行，诊断省略原始配置值。

## 快速开始

安装 [MoonBit 工具链](https://www.moonbitlang.com/download/) 和 [Node.js 22+](https://nodejs.org/)。在仓库根目录构建命令行工具。

```sh
moon build --target js --release
node _build/js/release/build/cmd/envledger/envledger.js check examples/contract.json examples/staging.env.sample
```

通过时输出 `No findings.`。仓库也公开了故意出错的样例和一次不兼容的变更。

```sh
node _build/js/release/build/cmd/envledger/envledger.js --json check examples/contract.json examples/broken.env.sample
node _build/js/release/build/cmd/envledger/envledger.js diff examples/contract.json examples/next-contract.json
```

滚动部署时，先运行 `rollout` 查找共同配置的阻塞项。下面的变更收窄了端口范围，但两版仍可共享一份新配置。`fixture` 生成的样例通过两版检查。

```sh
node _build/js/release/build/cmd/envledger/envledger.js rollout examples/contract.json examples/transition-contract.json
node _build/js/release/build/cmd/envledger/envledger.js fixture examples/contract.json examples/transition-contract.json > shared.env
node _build/js/release/build/cmd/envledger/envledger.js check examples/contract.json shared.env
node _build/js/release/build/cmd/envledger/envledger.js check examples/transition-contract.json shared.env
```

对 `next-contract.json` 执行 `rollout` 会报 `required_by_new_only`。新版强制要求 `SERVICE_REGION`，旧版的严格键策略拒绝该键，所以不存在能同时通过两版的文件。过渡版本把这个键设为可选，留出迁移窗口。合成值用于测试，生产环境的凭据和业务有效性由实际应用提供和验证。

| 命令 | 用途 |
| --- | --- |
| `check CONTRACT INPUT` | 检查一个 dotenv 文件，定位格式错误和声明差异 |
| `diff BEFORE AFTER` | 检查版本间删键、必填变化、类型变化、整数范围收窄和枚举选项减少 |
| `rollout BEFORE AFTER` | 检查两份契约是否存在共同配置 |
| `fixture BEFORE AFTER` | 将可被两份契约接受的合成 dotenv 写到标准输出 |
| `--json` | 放在子命令前，输出 JSON 诊断数组 |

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

核心接受字符串，CLI 负责文件读取和退出码。用 `parse_contract` 构建契约，再调用 `audit`、`breaking_changes` 或 `plan_rollout`。共同配置判定对两版必填键取并集，逐键求约束交集。整数按闭区间求交，枚举用另一侧的规则筛选。可选字段可以省略。库在 JS 和 Wasm GC 上执行，命令行入口使用 Node.js。

```sh
moon check --target js --deny-warn
moon test --target js
moon test --target wasm-gc
node --test tests/cli.test.mjs
```

CLI 集成测试需要先运行快速开始中的构建命令。

## 实现与许可证

EnvLedger 采用 MIT 许可证，开发中使用了 Codex 辅助实现、测试和文档。MoonBit 生态已有 [EnvGuard-MBT](https://github.com/a2501016289-afk/envguard-mbt) 负责对照 `.env.example` 审计实际配置，[ConfigScope](https://github.com/Noverberrain/ConfigScope) 负责对比配置快照、检查候选值和消费者约束，[ComposeEnvAudit](https://github.com/cn-cheems/compose-env-audit) 检查 Compose 环境绑定。[EvoWitness](https://github.com/CJR-ai-nb/evowitness) 生成一版接受、另一版拒绝的 JSON 反例。EnvLedger 求解的是两份 dotenv 契约共同接受的配置，并将生成的 dotenv 样例交回两版校验器复核。
