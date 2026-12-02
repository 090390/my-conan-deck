# 카드 효과 DSL (초안 v1)

이 문서는 `supabase/seed/card_effect_definitions.json`에 쓰는 카드 효과 데이터 형식과 각 실행 명령의 의미를 정의합니다. 카드의 한국어 표시 문구는 기존 `public/card-translations.ko.json`에 계속 두고, 이 파일에는 **규칙 엔진이 읽을 조건과 명령만** 넣습니다.

## 실제 대전 연결

카드 효과의 권위 있는 실행은 Supabase PostgreSQL의 서버 측 DSL 실행기에서 처리합니다. `supabase/seed/card_effect_definitions.json`은 기준 카탈로그이며, 배포 DB의 `private_card_effect_catalog_v1`에도 같은 정의가 등록되어야 실제 대전에서 발동합니다. 트리거, 선택 대기, 비용 지불, 카드 이동, 상대 확인은 서버 트랜잭션 안에서 처리하고 브라우저는 JSON을 직접 실행해 상태를 변경하지 않습니다.

새 DSL 명령이나 트리거를 추가할 때는 정의 파일만 고치지 말고 실행기, 발동 이벤트 전달 경로, AI 선택 정책, 검증기, 이 문서를 함께 갱신합니다. DB 마이그레이션은 `supabase/migrations`에 보존합니다.

## 최상위 형식

- `schemaVersion`: 이 DSL의 버전. 현재 `1`.
- `language`: 고정 식별자 `conan-card-effect-dsl`.
- `definitions`: 효과 목록. 카드 하나에 등장 효과와 반응 효과가 함께 있으면 별도의 정의로 나눕니다.

각 효과 정의는 다음 필드를 사용합니다.

- `effectId`: 프로젝트 전체에서 유일한 효과 ID.
- `cardIds`: 기존 카드 데이터의 `ID:xxxx` 번호를 네 자리 문자열로 저장합니다. 인쇄판 코드와 한국어 별명은 여기에 넣지 않습니다.
- `trigger`: 발동 이벤트와 타이밍.
- `conditions`: 모두 참이어야 하는 조건 배열. 비어 있으면 조건이 없습니다.
- `steps`: 위에서 아래 순서로 실행할 명령 배열.
- `saveAs`: 선택/반응 결과를 저장할 변수명. 후속 명령은 `vars.변수명.count` 또는 `vars.변수명`으로 결과를 참조합니다.
- `when`: 각 명령의 실행 조건. 거짓이면 해당 명령만 건너뛰고 다음 명령으로 진행합니다.

## 이벤트와 조건

현재 사용 중인 주요 이벤트:

- `character.entered_field`: 캐릭터가 현장에 들어온 직후.
- `character.removed_from_field`: 캐릭터가 현장에서 벗어난 직후.
- `character.activated_ability`: 캐릭터의 선언 능력을 발동할 때.
- `character.acted`: 캐릭터가 추리 또는 사건 액션을 마쳤을 때.
- `character.contact_removed_opponent`: 컨택으로 상대 캐릭터를 실제 리무브했을 때.
- `evidence.card_removed`: 증거가 리무브되었을 때(히라메키 등).
- `case.solution_entered`: 사건이 해결편으로 바뀐 직후.
- `case.activated_ability`: 사건 카드의 선언 능력을 발동할 때.
- `event.played`: 이벤트를 사용했을 때.
- `event.resolved`: 이벤트 효과가 끝나고 이벤트 카드가 리무브 에이리어로 이동한 직후.
- `continuous.recalculate`: 지속 효과를 다시 계산할 때.
- `opponent.deduction.declared`: 상대가 추리를 선언하고 반응을 받을 수 있는 시점.

조건의 `fact`는 서버 이벤트 문맥에서 읽는 경로입니다. 예: `player.partner.color`, `player.case_phase`, `player.evidence.facedown_count`, `entry.method`, `entry.action_type`, `entry.source.level`, `entry.source.color`, `entry.source.has_trait.<trait>`, `entry.source.is_watched_card`, `contact.character_instance_ids`, `contact.has_level_ge_8`, `contact.has_level_le_7`, `source.has_keyword.<keyword>`, `player.field.count_trait.<trait>`, `player.field.count_distinct_name_level_trait.<level>.<trait>`, `source.is_active`, `source.has_keyword.draw_on_action`, `entry.source.has_trait.소년탐정단`, `entry.source.color`, `player.field.count_trait.소년탐정단`, `player.field.count_distinct_name_level_trait.4.소년탐정단`, `vars.selected_red.count`.

지원 조건 연산자:

- `equals`: 값이 같은지 확인.
- `in`: 왼쪽 값이 `value` 배열에 포함되는지 확인.
- `less_than`, `greater_than`, `greater_than_or_equal`: 숫자 비교.

`entry.method` 값은 `character_ability` 또는 `event_effect`처럼 진입을 발생시킨 규칙 원인을 나타냅니다. 일반적인 기본 등장에는 이 조건이 일치하지 않아야 합니다.

## 실행 명령 목록

명령은 서버 실행기가 허용 목록에 있는 것만 실행해야 합니다. 임의의 함수 이름이나 SQL, JavaScript 코드를 JSON에 담아 실행해서는 안 됩니다.

| 명령 | 의미와 필수 인자 |
|---|---|
| `refill_deck_from_remove_area` | 덱 카드 수가 조건보다 적으면 남은 덱과 리무브 에이리어를 합쳐 덱을 만들고 섞습니다. `includeRemainingDeck`, `includeRemoveArea`, `shuffle` 사용. |
| `peek_top_cards` | 덱 위에서 최대 `count`장 확인하고 `saveAs`에 카드 인스턴스를 기록합니다. `allowFewer: true`이면 부족한 수만큼 확인합니다. |
| `select_cards` | `from` 영역/변수에서 `min`~`max`장을 선택합니다. `filter`, `targetController`, `optional`, `saveAs`, `excludeVariables`를 지원합니다. `excludeVariables`에 이미 선택한 변수들을 지정하면 중복 선택하지 않습니다. 최대 0장은 선택하지 않는 선택을 허용합니다. |
| `reveal_cards` | `from` 결과를 `to` 대상에게 공개합니다. `awaitAcknowledgement: true`이면 상대 확인 응답 전에는 다음 단계로 넘어가지 않습니다. |
| `move_cards` | 카드 인스턴스를 `from`에서 `to` 영역으로 이동합니다. 증거로 이동할 때 `faceUp: false`를 지정하면 뒷면 증거로 놓습니다. |
| `filter_cards` | 앞 단계 변수 `from`에서 `filter` 조건에 맞는 카드만 선택 UI 없이 골라 `saveAs` 변수에 저장합니다. 카드를 실제로 이동하지 않으며, 적격 카드 수는 `vars.변수명.count`으로 조건 판정에 사용할 수 있습니다. |
| `move_unselected_to_deck_bottom` | 확인한 카드 중 `selectedVariable`에 포함되지 않은 카드를 덱 아래로 옮깁니다. `order: player_choice`는 사용자가 순서를 정한다는 뜻이며, `order: shuffle`은 미선택 카드를 섞어 이동합니다. |
| `move_unselected_to_zone` | 확인한 카드 중 선택 변수에 포함되지 않은 카드를 지정한 영역으로 이동합니다. `to`, `selectedVariable`, `order`를 사용합니다. |
| `return_unselected_to_deck_top` | 확인한 카드 중 선택 변수에 포함되지 않은 카드를 원래 덱의 맨 위에 원래 순서대로 복귀시킵니다. `from`, `selectedVariable`을 사용합니다. |
| `stun_action_character` | `evidence.card_removed` 문맥에 전달된 현재 액션 캐릭터 인스턴스를 스턴시킵니다. 대상 인스턴스가 없으면 아무것도 변경하지 않습니다. |
| `grant_keyword` | 카드에 임시 키워드를 부여합니다. `target`, `keyword`, `duration`을 사용합니다. 지속 키워드는 턴 종료 때 만료되어야 합니다. |
| `modify_stat` | 대상 카드의 수치를 바꿉니다. `stat`, `amount`, `duration`, `stacking`을 사용합니다. 기존 기본 AP를 덮어쓰지 말고 임시 보정으로 저장합니다. |
| `offer_reaction` | 반응 선택 창을 만들고 플레이어 선택까지 실행을 일시 정지합니다. 선택 결과는 `saveAs`에 저장합니다. |
| `pay_cost` | 선택된 반응의 비용을 결제합니다. 현재 명령 `sleep_source_character`는 발동한 캐릭터를 슬립 상태로 만듭니다. |
| `remove_contact_target_from_context` | 컨택 문맥에 저장된 상대 접촉 캐릭터를 리무브하고 컨택을 종료합니다. |
| `set_mislead_value` | 카드가 현장에 있는 동안 기존 추리 응답 규칙에서 사용할 `mislead_value`를 설정합니다. `value`는 0~3, `duration`은 `while_in_field`입니다. Conan TCG의 LP는 생명력이 아니라 추리로 얻는 증거 장수이므로, 미스리드는 기존 증거 획득량 감소 처리에 연결합니다. |

### 실행기 계약

1. 트리거 발생 시 `cardIds`와 `trigger.event`가 일치하는 정의를 찾습니다.
2. 모든 `conditions`를 서버 문맥에서 평가합니다.
3. `steps`를 순서대로 실행합니다. 선택·상대 확인·반응 응답이 필요하면 실행 위치와 문맥을 보존한 대기 상태를 저장하고, 응답 후 그 단계 다음부터 이어갑니다.
4. 효과 실행은 서버 권위 상태에만 적용합니다. 공개되어도 되는 카드만 상대에게 노출합니다.
5. `duration: turn_end` 보정은 턴 종료 처리에서 만료시킵니다. 원래 카드의 AP나 영구 키워드를 수정하지 않습니다.
6. 발동 이벤트 ID와 카드 인스턴스 ID로 중복 발동을 막고, 플레이어가 아직 응답하지 않은 효과가 있으면 다음 행동으로 건너뛰지 못하게 합니다.

## 예시 해석 메모

- **ID:0062**: 덱이 4장 미만이면 리무브 에이리어와 남은 덱을 합쳐 섞습니다. 이후 최대 4장을 확인하고, 선택한 적 카드를 상대가 확인한 다음 패에 넣습니다. 미선택 카드는 원하는 순서로 덱 아래에 놓고, 실제로 패에 추가한 경우에만 손패 1장을 리무브합니다.
- **ID:0110**: 파트너의 색이 녹색일 때 이번 턴 동안 자신에게 `charge`(한국어 표시명: 돌격)를 부여합니다.
- **ID:0011**: 다른 캐릭터 능력 또는 이벤트 효과로 등장했고, 그 효과의 원본 카드 레벨이 3 이상인 경우에만 캐릭터 최대 1장의 AP를 턴 종료까지 2000 올립니다.
- **ID:0223**: 등장 시 캐릭터 최대 1장의 AP를 턴 종료까지 1000 내립니다. 별도 반응 정의는 상대 추리 중 액티브 상태일 때만 제안되며, 발동 선택 시 이 카드를 슬립시키고 상대 추리에 LP -1을 적용합니다.

## 검증

저장소 루트에서 다음 명령으로 구조와 명령 인자, 변수의 사용 순서를 확인합니다.

```bash
npm run validate:card-effects
```

검증 통과는 데이터 형식의 일관성을 뜻합니다. 실제 활성화 여부는 대응하는 DB 마이그레이션과 라이브 카탈로그 등록 여부까지 확인해야 합니다.


추가 트리거: `event.played`는 이벤트 카드 사용 시 발생하며, `event.resolved`는 그 효과가 모두 끝나 이벤트 카드가 리무브 에이리어로 이동한 뒤 발생합니다. 이벤트 사용 후 반응 효과는 반드시 해결 완료 이벤트에 연결해야 합니다.

동적 fact 필터: `filter.value`에 `{ "fact": "player.file.count" }`를 지정하면 현재 파일 수를 읽어 카드 레벨과 비교할 수 있습니다.


## 백청덱 추가 구현 명령

실행 엔진은 이제 `field_watch` 트리거, `both_fields`, `opponent_hand`, `attached_cards` 대상 출처, 선택한 증거를 지정해 뒤집는 `flip_evidence`, 턴 종료 시 덱 아래로 되돌리는 `schedule_move_to_deck_bottom`, 현재 컨택 중 AP 보정 `modify_contact_ap`, 임시 인연 별명 `grant_bond_alias` 및 특수 컨택 `start_contact` 명령을 지원합니다. `charge`(일반), `charge_character`, `charge_case` 키워드는 캐릭터 행동과 사건 행동의 즉시 행동 조건에 별도로 반영됩니다.


## 녹 헤카 컨트롤 초기 구현

초기 구현은 뱀남자(ID:0652), 오니마루 타케시(ID:0661), 토야마 카즈하(ID:0860), 핫토리 헤이지(ID:0861), 핫토리 헤이지(ID:0404), 쿠니스에 테루아키(ID:1090), 이벤트(ID:0427, ID:0729), 사건(ID:0666)의 정의를 추가했습니다. ID:0666은 해결편 진입 시 손패 리무브와, 해결편에서 핫토리 헤이지 또는 토야마 카즈하가 현장에 있을 때 사용하는 턴 1회 선언 능력을 별도 트리거로 처리합니다.

ID:0860의 녹색 이벤트 사용 후 제거 효과는 `event.resolved`를 사용합니다. ID:0652의 등장 효과에서 증거를 뒷면으로 놓는 처리는 `move_cards.faceUp: false`로 표현합니다. 아직 타깃 범위나 원래 능력 무효화처럼 의미 확인 또는 추가 런타임 구현이 필요한 정의는 검토 완료로 간주하지 않습니다.


## 손패 수 계산과 동적 드로우

- `calculate_hand_difference`는 현재 손패 수와 `targetCount`의 차이를 계산합니다. `mode: "deficit"`은 목표보다 부족한 장수, `mode: "excess"`는 목표보다 많은 장수를 `saveAs` 숫자 변수에 저장합니다.
- `draw_cards`는 고정 `count` 외에 `countFrom: "vars.name"`으로 계산된 장수만큼 드로우할 수 있습니다. 손패를 2장으로 보충하거나 2장까지 줄이는 효과에 사용합니다.
- `select_cards.excludeSource: true`는 후보 목록에서 효과 발동 원본 캐릭터를 제외합니다.
- `offer_reaction.reactionId`는 AI가 선택지를 카드별로 판단하도록 전달되는 안정적인 선택 ID입니다.
- 일반적인 선언 능력은 원본 캐릭터가 슬립 상태여도 발동할 수 있습니다. 단, 능력에 `pay_cost: sleep_source_character`가 있으면 액티브 상태에서 비용을 지불해야 합니다. `allowStunnedSource: true`는 카드 문구가 스턴 상태 발동을 명시적으로 허용하는 경우에만 사용합니다.


## 경동조 덱 추가 구현

- **ID:0147 후루야 레이**: 파트너 색이 황일 때 등장 시 손패 1장 리무브를 선택 비용으로 제시합니다. 비용을 지불하면 기본 대상 규칙에 따라 상대 현장의 AP 8000 이하 캐릭터를 최대 1장 리무브합니다.
- **ID:1162 후루야 레이**: 황색 파트너 조건에서 `charge_character`를 지속 부여합니다. 상대 턴 중 현장에서 리무브되면 덱 위 1장을 비공개로 확인하고, 선택하지 않은 카드는 `return_unselected_to_deck_top`으로 원래 위치에 복귀시킵니다. 해결편 히라메키는 증거 제거 이벤트 문맥의 액션 캐릭터를 `stun_action_character`로 스턴시킵니다.
- **ID:1164 경찰학교의 목욕탕 청소(PR320)**: 해결편 진입 시 손패 1장을 리무브합니다. 해결편에서 후루야 레이가 현장에 있고 뒷면 증거가 2장 이상이면 턴 1회 선언 능력을 노출해 증거 2장을 뒤집고, 덱 위 2장에서 경찰학교 동기 캐릭터를 최대 1장 공개·패에 추가하며 나머지를 리무브합니다.
- `player.evidence.facedown_count`는 앞면이 아닌 증거 수를 반환하는 fact입니다. `character.removed_from_field` 및 `evidence.card_removed` 이벤트의 선택/후속 효과는 서버 이벤트 문맥을 통해 실행됩니다.


## 액션 선언과 이벤트 해결 시점

`character.acted`는 캐릭터가 액션을 선언하고 대상을 지정한 직후, 상대의 가드/컷인 응답을 기다리기 전에 발생합니다. 효과 실행으로 대기 상태가 생기면 원래 응답(pending action)을 저장해 효과 완료 후 복구합니다. `event.resolved` 필드 감시는 이벤트 카드의 효과가 끝나 리무브 에이리어로 이동한 뒤 실행되며, Next Hint에서 사용한 이벤트의 `entry.method`도 전달합니다.
