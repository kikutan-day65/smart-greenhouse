# データベース設計

## 確定事項

DB製品にはPostgreSQLを採用し、測定機器とは独立してデータを保存する。初期検証ではローカルのDockerコンテナでPostgreSQLを実行する。将来の配置先は未決定とする。

Pythonのクラスと各テーブルの対応付けにはSQLAlchemy ORMを使用する。PostgreSQLへの接続にはPsycopg 3を使用する。

DBスキーマのマイグレーションにはAlembicを使用する。

## ER図

```mermaid
erDiagram
    devices ||--o{ measurements : measures
    locations ||--o{ measurements : contains

    devices {
        bigint id PK
        varchar name UK
        timestamptz created_at
        timestamptz updated_at
    }
    locations {
        bigint id PK
        varchar name UK
        timestamptz created_at
        timestamptz updated_at
    }
    measurements {
        bigint id PK
        bigint device_id FK
        bigint location_id FK
        timestamptz measured_at
        numeric temperature
        numeric humidity
        timestamptz created_at
    }
```

## devices

測定機器そのものの情報を管理する。

| カラム | PostgreSQL型 | 制約 | 意味 |
|---|---|---|---|
| id | BIGINT | PK、自動採番 | 内部識別子 |
| name | VARCHAR | NOT NULL、UNIQUE | 機器名 |
| created_at | TIMESTAMPTZ | NOT NULL | 登録日時 |
| updated_at | TIMESTAMPTZ | NOT NULL | 機器情報の最終更新日時 |

新規登録では両日時を現在日時とし、機器情報が変更されたときだけupdated_atを更新する。測定結果の追加時には更新しない。created_atは実際の稼働開始日時そのものではない。

## locations

測定場所を管理する。住所・緯度経度などは不要。

| カラム | PostgreSQL型 | 制約 | 意味 |
|---|---|---|---|
| id | BIGINT | PK、自動採番 | 内部識別子 |
| name | VARCHAR | NOT NULL、UNIQUE | 測定場所名 |
| created_at | TIMESTAMPTZ | NOT NULL | 登録日時 |
| updated_at | TIMESTAMPTZ | NOT NULL | 場所情報の最終更新日時 |

日時の更新方針はdevicesと同様とする。

## measurements

測定時の事実を追記型（Append-only）で保存する。

| カラム | PostgreSQL型 | 制約 | 意味 |
|---|---|---|---|
| id | BIGINT | PK、自動採番 | 測定レコード識別子 |
| device_id | BIGINT | NOT NULL、FK → devices.id | 測定機器 |
| location_id | BIGINT | NOT NULL、FK → locations.id | 測定場所 |
| measured_at | TIMESTAMPTZ | NOT NULL | 実際の測定日時 |
| temperature | NUMERIC(4,1) | NOT NULL | 温度（℃） |
| humidity | NUMERIC(4,1) | NOT NULL | 相対湿度（%RH） |
| created_at | TIMESTAMPTZ | NOT NULL | DB登録日時 |

測定結果は通常の運用では更新せず、updated_atを設けない。測定日時と登録日時は通信遅延などで異なる可能性があるため両方保持する。

NUMERIC(4,1)は小数点以下1桁、全4桁の十進数。例えば27.1℃、55.0%RH、100.0%RHを保存できる。タイムゾーンはアプリでAsia/Tokyoとして扱う。TIMESTAMPTZは時点を保持する型であり、元のタイムゾーン名を保存する型ではない。

## 設計理由

- 機器、場所、測定結果はそれぞれ独立したエンティティとして管理する。
- devicesには機器自身の情報のみを持たせる。measurementsに両FKを持たせることで、機器が温室AからBへ移動しても過去の測定場所が変わらないようにする。
- 主キーには代理キーを使い、機器名や場所名の変更によって外部キーの更新が必要になることを避ける。業務上の一意性はUNIQUEで保証する。
- BIGINT自動採番で十分な識別子範囲を確保し、全テーブルのID型を統一する。分散ID生成の要件がないためUUIDを採用しない。
- NUMERICを用い、小数点第一位までの測定値を十進数で保持する。

## 実装時の検討事項（未確定）

- ID自動採番の具体的なDDL、VARCHARの長さ、日時生成・更新の実装方法
- MQTTの再送による重複登録への対策
- 相対湿度0〜100のCHECK制約・入力バリデーション（温度範囲は実機選定後に検討）
- 最新値・24時間履歴を取得するためのインデックス、同時刻の扱い
- 外部キーの削除時の挙動
- 機器・場所の初期登録および名称変更時の識別方法
- 小数点以下の丸め方、保存前の検証

MQTT Payloadのdevice_idは文字列の外部識別子であり、DBのmeasurements.device_id（BIGINTのFK）とは異なる。初期の対応案はdevices.nameから内部IDを引くこと。同様にlocationはlocations.nameから内部IDを引く。この対応方法と未登録データの扱いは実装前に確認する。
