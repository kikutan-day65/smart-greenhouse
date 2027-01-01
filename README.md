# Smart Greenhouse

温室の温度と湿度を観測し、将来はスマートフォンから測定履歴を確認するための個人開発プロジェクトです。

現在はPublisherの開発環境を検証する段階です。Publisherは `Hello, Smart Greenhouse!` を1回出力して正常終了します。仮想センサー、MQTT通信、DB保存は未実装です。

## WSL2でのセットアップ

Ubuntu上でGit、GNU Make、uv、Docker（BuildKitとComposeを含む）を使用します。Docker Desktopを使う場合は対象のWSLディストリビューションとの連携を有効にしてください。初回はイメージやパッケージを取得するためにネットワーク接続が必要です。

```bash
git clone https://github.com/kikutan-day65/smart-greenhouse.git
cd smart-greenhouse
```

既にクローン済みの場合はリポジトリのルートに移動してください。以降のコマンドはすべてそこで実行します。

```bash
make --version
uv --version
docker version
docker compose version
uv sync --locked --all-packages
uv run --locked --package publisher python -m publisher
```

`docker version` でClientとServerの両方が表示されることを確認します。uvは `.python-version` に従ってPython 3.15系を選び、ルートの `.venv` にWorkspace全体を同期します。VS CodeでWSL側のフォルダーを開き、Pythonインタープリターに `.venv/bin/python` を指定できます。

## Dockerで実行する

コマンドを忘れたら `make` で一覧を表示できます。この段階では環境変数ファイルの準備は不要です。

| コマンド | 確認すること |
|---|---|
| `make dev` | developmentで挨拶を1回出力する |
| `make runtime` | runtimeでも同じ出力になる |
| `make test` | developmentでpytestが起動時の出力と正常終了を確認する |
| `make lint` | developmentでRuffがPublisherのコードとテストを静的解析する |

各コマンドはComposeの `run --rm --build` を使います。起動前にビルドを行い、終了後にコンテナを削除します。イメージとビルドキャッシュは再利用できます。

## ソースコードの変更が反映される仕組み

共通の [compose.base.yaml](compose.base.yaml) に用途別の設定を重ね、[Dockerfile](services/publisher/Dockerfile) のビルド対象を選びます。

| 項目 | [development](compose.dev.yaml) | [runtime](compose.runtime.yaml) |
|---|---|---|
| Publisherの参照先 | WSL側のソースコード | イメージにインストールしたパッケージ |
| バインドマウント | Publisherの `src/` と `tests/` を読み取り専用で共有 | なし |
| pytest・Ruff | あり | なし |
| Pythonコードの変更 | 次の起動で反映 | 再ビルド後に反映 |

違いを試すには、先に両イメージをビルドし、[起動処理](services/publisher/src/publisher/__main__.py) の出力を一時的に変更します。次のコマンドで再ビルドせずに実行すると、developmentだけ出力が変わります。確認後は変更を戻してください。

```bash
docker compose -f compose.base.yaml -f compose.dev.yaml run --rm publisher
docker compose -f compose.base.yaml -f compose.runtime.yaml run --rm publisher
```

## 依存関係とテスト

[Workspace定義](pyproject.toml) にメンバーを登録し、[Publisherの設定](services/publisher/pyproject.toml) に依存関係を宣言します。解決結果は共通の [uv.lock](uv.lock) に記録します。コンテナはそれぞれ専用の `/opt/venv` にPublisherの依存関係を同期します。依存関係を変更したらロックファイルを更新し、対象のイメージを再ビルドしてください。

WSL側でもテストと書式の確認ができます。コードの編集や自動修正はWSL側で行います。

```bash
uv run --locked --package publisher pytest services/publisher/tests
uv run --locked --package publisher ruff check services/publisher
uv run --locked --package publisher ruff format --check services/publisher
```

## 設計書

- [要件定義](docs/requirements.md)
- [システム構成と開発環境](docs/architecture.md)
- [MQTT通信・測定データ仕様](docs/mqtt-design.md)
- [データベース設計](docs/database-design.md)
