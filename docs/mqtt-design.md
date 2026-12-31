# MQTT通信・測定データ仕様

## 確定した通信仕様

| 項目 | 内容 |
|---|---|
| プロトコル | MQTT 5.0 |
| Topic | greenhouse/measurements |
| Topic数 | 1（機器・場所・温度・湿度ごとに分けない） |
| Publisher | Pythonの測定・送信プログラム |
| Broker | Eclipse Mosquitto |
| Pythonクライアントライブラリ | paho-mqtt（Publisher・Subscriber共通） |
| Subscriber | Pythonの受信・保存プログラム |
| Payload | JSON |
| 送信頻度 | 60秒ごとの測定結果 |

Topicは配信先の分類に使う名前。Publisherが指定したTopicを購読するSubscriberにBrokerがメッセージを配送する。Broker自体はDB登録を行わない。

## Payload

| フィールド名 | Python型 | JSON型 | 内容 |
|---|---|---|---|
| device_id | str | string | 測定機器の外部識別子 |
| location | str | string | 測定場所名 |
| measured_at | datetime | string | 測定日時 |
| temperature | float | number | 温度（℃） |
| humidity | float | number | 相対湿度（%RH） |

日時はタイムゾーン付きdatetimeとして扱い、Asia/Tokyoを採用する。JSONにdatetime型はないため、通信時はタイムゾーン付きISO 8601文字列にする。

温度・湿度はDBでNUMERIC(4,1)として小数点第一位まで保存する。Payload JSONの数値自体は文字列表現として末尾の0を保証するものではない。丸め・厳密な型変換の詳細は実装時に決める。

### メッセージ例

Topic: `greenhouse/measurements`

```json
{
  "device_id": "sensor-001",
  "location": "greenhouse-a",
  "measured_at": "2026-12-26T13:00:00+09:00",
  "temperature": 22.5,
  "humidity": 65.2
}
```

## 処理の流れ

1. 仮想センサーで温度・湿度を取得し、測定日時を付与する。
2. Publisherが機器ID、場所、日時、温度、湿度を含むJSONをPublishする。
3. BrokerがTopicを購読しているSubscriberに配信する。
4. SubscriberがPydanticで受信したJSONの妥当性を検証する。
5. 機器・場所のDB内部IDを解決し、measurementsにINSERTする。

機器や場所を識別する情報はPayloadに含めるため、初期段階ではTopicの細分化は不要。

## 未確定事項

- QoS、Retain、セッション設定
- 接続・再接続、通信停止中の測定データの扱い
- 重複メッセージと未登録機器・場所への対応
- 不正データ・DB保存失敗時の挙動
- 認証・TLS、Topicのアクセス制御

MQTTの配信保証とPostgreSQLへの保存成功は別である。必要な信頼性を実装時に検討する。

## 最初の検証

最初はDBへの保存を行わず、仮想センサーから送信されたJSONがSubscriberのターミナルに出力されることを確認する。その後、データ検証とDB登録を追加する。
