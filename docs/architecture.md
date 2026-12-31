# システム構成

## 確定した基本構成

```mermaid
flowchart TD
    subgraph Core["初期開発：IoTコア"]
        S["仮想温湿度センサー"] --> P["Python Publisher"]
        P -->|"MQTT 5.0: greenhouse/measurements"| B["Eclipse Mosquitto"]
        B -->|"購読メッセージ"| C["Python Subscriber"]
        C -->|"検証・INSERT"| DB[("PostgreSQL")]
    end
    subgraph Later["後続開発"]
        API["バックエンド"] <-->|"データ取得"| DB
        Web["Webブラウザ"] <-->|"HTTP"| API
    end
```

実物のセンサーは後から仮想センサーの代わりに導入する。初期段階ではすべてローカルの開発環境で動作させる。

## 各要素の責務

| 要素 | 責務 |
|---|---|
| 仮想センサー | 疑似的な温度・湿度を取得する |
| Publisher（Python） | 60秒ごとに測定し、測定データをJSONでPublishする |
| MQTT Broker | Topicに基づきSubscriberへメッセージを配信する |
| Subscriber（Python） | JSONを受信・検証し、機器と場所を特定してDBに保存する |
| PostgreSQL | 機器・場所・測定履歴を永続化する |
| バックエンド（後続） | 最新値と時系列データを提供する |
| Web画面（後続） | ブラウザで最新値とグラフを表示する |

## 設計判断と理由

- センサーとデータ処理を分離する。仮想センサーから実機への切り替え時、通信・保存処理を再利用しやすくするため。
- MQTTを採用する。IoT向けの軽量なメッセージングとPub/Subモデルを実際に試し、将来の複数受信処理や双方向通信への発展を見据えるため。今回はHTTPでも実現可能であり、性能上MQTTが必須という判断ではない。
- DBを測定機器から独立させる。測定機器の故障時にも保存済みデータを保持でき、遠隔閲覧や一元管理に発展させやすいため。データ量だけが分離の理由ではない。
- PostgreSQLを採用する。初期はローカルで十分で、後から外部環境へ移行できる。
- Webブラウザを採用する。初期段階でネイティブアプリを用意せずにスマートフォンから閲覧するため。

## ローカル開発環境

WSL2上でIoTコアの全サービスをDockerコンテナとして実行し、Docker Composeで管理する。各サービスを個別に起動できるため、段階ごとに動作を確認できる。

| 検証段階 | この段階で追加するコンテナ |
|---|---|
| 1. 仮想センサー | Publisher（仮想センサーを含む） |
| 2. MQTT通信 | MQTT Broker、Subscriber |
| 3. DB保存 | PostgreSQL |

### Python開発環境

新しい技術を試すため、Python 3.15系を採用する。仮想環境とパッケージの管理にはuvを使用する。
PublisherとSubscriberのDockerベースイメージには、どちらも `python:3.15-slim-trixie` を使用する。軽量性とPythonパッケージの互換性を重視し、Debianのメジャーバージョンを13（trixie）に固定する。
必要なライブラリや実機との互換性などの問題で開発を進められない場合は、動作を確認できるバージョンまで段階的に下げる。

### Dockerイメージへのuvの導入

PublisherとSubscriberの両方で、uv公式イメージからuvとuvxをコピーする。ビルドの再現性を高めるため、採用時の最新安定版である `0.14.0` に固定する。更新時は両サービスのバージョンを合わせて変更する。

```dockerfile
COPY --from=ghcr.io/astral-sh/uv:0.14.0 /uv /uvx /bin/
```

### Dockerイメージのマルチステージビルド

PublisherとSubscriberはそれぞれ1つのDockerfileで開発用と実行用のイメージを定義する。共通設定の重複を避け、開発ツールを含まない実行用イメージでもローカルで動作確認できるようにする。

| ステージ | 派生元 | 役割 |
|---|---|---|
| `base` | `python:3.15-slim-trixie` | uv・uvxの導入など、両ステージ共通の設定 |
| `development` | `base` | サービスの実行に必要な依存関係に加え、pytest・Ruffなどの開発ツールを導入 |
| `runtime` | `base` | サービスの実行に必要な依存関係だけを導入し、通常実行や結合テストに使用 |

### Dockerビルドキャッシュ

PublisherとSubscriberの開発用・実行用イメージでは、次の2つを併用する。

- **レイヤーキャッシュ**：ルートと各Workspaceメンバーの `pyproject.toml`、共通の `uv.lock` を先にコピーし、対象サービスの外部依存パッケージをインストールする。その後、必要なソースコードをコピーして自作パッケージを同期する。ソースコードだけを変更した場合は、外部依存パッケージのインストール結果を再利用できる。
- **BuildKitのキャッシュマウント**：ビルド中に `uv sync` を実行する `RUN` に `--mount=type=cache,target=/root/.cache/uv` を指定する。依存関係の変更で同期を再実行する場合も、uvのキャッシュに残っているパッケージを再利用し、再ダウンロードを減らす。

### WSL側の開発環境

Dev Containersは使用せず、VS CodeでWSL側のプロジェクトを開く。ルートにuvで作成する `.venv` の `.venv/bin/python` をPythonインタープリターに指定する。

WSL側では `uv sync --all-packages` でWorkspaceの全メンバーとその依存関係を1つの仮想環境に同期し、各サービスのコード補完や静的解析に使う。依存関係の宣言漏れはこの環境で気づきにくいため、各サービスの動作は個別のDockerイメージで確認する。

### コンテナ内のPython仮想環境

PublisherとSubscriberの開発用・実行用で、uvの仮想環境をそれぞれ `/opt/venv` に配置する。ソースコードのマウント先から分離し、ホストや他のコンテナとは共有しない。

共通ステージで以下を設定し、コンテナ内では手動でactivateせずに仮想環境のPythonを使えるようにする。

```dockerfile
ENV UV_PROJECT_ENVIRONMENT=/opt/venv
ENV PATH="/opt/venv/bin:$PATH"
```

### Docker Composeの構成

ファイル名から役割を判断できるよう、ルートに次の3ファイルを置く。共通設定を先に、用途別の差分を後に `-f` で指定する。

| ファイル | 役割 |
|---|---|
| `compose.base.yaml` | サービス定義やビルドコンテキストなどの共通設定 |
| `compose.dev.yaml` | 開発用の差分。Pythonサービスは `development` を使い、ソースコードをバインドマウントする |
| `compose.runtime.yaml` | 通常実行・結合テスト用の差分。Pythonサービスは `runtime` を使い、イメージに含めたソースコードで動作させる |

実行用はローカルでも使用する。本番環境の構成は未決定。実際に運用して実行用の差分を分ける利点が小さければ、共通設定と実行用設定を統合した2ファイル構成に見直す。

### 開発時のバインドマウント（構成C：サービス単位）

各コンテナから不要なホスト側ファイルにアクセスできないよう、`compose.dev.yaml` で次のディレクトリだけを同じ相対構成で `/app` 配下にマウントする。

| サービス | 段階ごとのマウント対象 |
|---|---|
| Publisher | 段階1から `services/publisher/src/` と `services/publisher/tests/` |
| Subscriber | 段階2から `services/subscriber/src/` と `services/subscriber/tests/` |
| 両サービス共通 | 段階2から `packages/measurement_schema/src/` |

上記のソースコードとテストはすべて読み取り専用（`:ro`）でマウントする。編集やRuffによる自動修正はWSL側で行う。コンテナ内のツールもマウント先には書き込めないため、キャッシュが必要な場合は書き込み可能な別の場所を使う。

WSL側の `.venv/`、`.git/`、他サービスのコードはマウントしない。必要な `pyproject.toml` と `uv.lock` はビルド時にコピーし、依存関係を変更したら対象イメージを再ビルドする。Alembic用のマウントはDB保存の実装前に別途検討する。

### 共通設定とサービス固有の環境変数

複数サービスで共有する設定はルート直下の `env/` に用途別に置き、サービス固有の設定は各サービスの `.env` に置く。設定の所在を明確にするため、共通項目がDB名だけでも `env/database.env` を独立させる。

| ファイル | 設定内容 | 読み込むサービス |
|---|---|---|
| `env/mqtt.env` | MQTT接続先、ポート、Topic | Publisher、Subscriber |
| `env/database.env` | DB名 | Subscriber、PostgreSQL |
| `services/publisher/.env` | 機器ID、測定場所、測定間隔 | Publisher |
| `services/subscriber/.env` | DB接続先などの受信側固有の設定 | Subscriber |
| `infra/postgres/.env` | PostgreSQL固有の初期化設定 | PostgreSQL |

`compose.base.yaml` の各サービスの `env_file` に、必要な共通設定と固有設定をこの順に指定する。PublisherにはDB接続情報を渡さない。

### 設定テンプレートと除外ファイル

- 各環境変数ファイルと同じ場所に、末尾に `.example` を付けたテンプレートを置く。安全なサンプル値と必要な説明を記載し、パスワードなどの秘密情報は空欄にする。
- ルートの `.gitignore` で実際の環境変数ファイル、仮想環境、キャッシュ、生成物、ログ、個人のエディタ設定を除外する。テンプレートと `uv.lock` はGitで管理する。
- ルートの `.dockerignore` は許可リスト方式とし、ビルドに必要な `pyproject.toml`、`uv.lock`、ソースコードなどだけを許可する。環境変数ファイルとテンプレート、仮想環境、キャッシュは除外する。各Dockerfileの `COPY` でサービスごとに必要なファイルを選ぶ。

### ディレクトリ構成と依存関係（構成C：uv Workspace）

各サービスの責務と必要なライブラリをコードの配置から把握できるように、PublisherとSubscriberを別々のPythonプロジェクトにする。ルートの `pyproject.toml` でWorkspaceを定義し、依存関係の解決結果は1つの `uv.lock` に記録する。

| 配置先 | 役割 | 追加時期 |
|---|---|---|
| `services/publisher/` | 仮想センサーと測定データの生成、段階2からMQTT送信 | 段階1 |
| `services/subscriber/` | MQTT受信と検証、段階3からDB保存とマイグレーション管理 | 段階2 |
| `packages/measurement_schema/` | 送受信で共有するPydanticの測定データ定義 | 段階2 |
| `infra/mosquitto/` | MQTT Brokerの設定 | 段階2 |

- 各サービスと共通パッケージの `pyproject.toml` に、それぞれの実行時依存関係を宣言する。開発やマイグレーション用のツールは用途別の依存グループで管理する。
- サービスごとにDockerfileを用意し、コンテナの仮想環境は共有しない。実行用イメージでは `uv sync --locked --package <サービス名> --no-default-groups` で対象サービスと必要な依存関係だけをインストールする。
- 段階3では、SubscriberにDB関連ライブラリを追加した後もPublisherの実行用イメージにSQLAlchemyやPsycopgが含まれないことを確認する。

依存関係の競合などでWorkspace全体のバージョン要件を両立できなくなった場合は、サービスごとに `uv.lock` を持つ独立構成（構成B）へ移行する。単一プロジェクトにまとめる構成Aは、各サービスの責務や依存関係を見分けにくくなるため採用しない。

## MQTTの技術選定

- BrokerにはEclipse Mosquittoを採用する。軽量で、ローカルでの小規模な通信検証に適している。
- PublisherとSubscriberには共通のPythonライブラリとしてpaho-mqttを採用する。接続や受信などのイベントをコールバックで確認できる。
- 通信規格にはMQTT 5.0を採用する。詳細な理由コードを使って通信失敗の原因を調べやすい。

## DBアクセス

SubscriberはSQLAlchemy ORMで機器・場所の検索と測定結果の登録を行う。SQLAlchemyからPostgreSQLへの接続にはDBドライバーとしてPsycopg 3を使用する。

## データ検証と開発ツール

| 採用技術 | 用途 |
|---|---|
| Alembic | DBスキーマの変更履歴を管理し、マイグレーションを実行する |
| Pydantic | Subscriberが受信した測定JSONの各項目を検証する |
| pytest | Pythonコードの自動テストを実行する |
| Ruff | Pythonコードの整形と静的解析（Lint）を行う |

## 未決定事項

テストの範囲、ログ・エラー処理、バックエンド・フロントエンドの技術、デプロイ先は未決定。

## 実機導入・遠隔公開に向けた注意

通信障害への対応、再接続、未送信データの一時保存、認証、TLSなどは必要に応じて別途設計する。実機や実際の温室を制御する段階では安全設計も必要になる。初期ローカル検証で外部公開・自動制御は行わない。
