
-- Martini deck: card-effect DSL definitions and runtime support.
-- Includes the Black Impact! solution-entry cost and its case ability. The
-- [증거 인멸] win action intentionally remains the normal solve_case action.

DO $migration$
DECLARE v_def text; v_anchor text; v_replacement text;
BEGIN
  v_def := pg_get_functiondef('public.private_card_effect_fact_v1(uuid,uuid,uuid,jsonb,jsonb,jsonb,text)'::regprocedure);
  IF strpos(v_def,'event.removed_by_controller')=0 THEN
    v_anchor := $anchor$ IF p_fact='source.instance_id' THEN
   RETURN to_jsonb(coalesce(p_source_card->>'instance_id',''));
 END IF;$anchor$;
    v_replacement := $replace$
 IF p_fact='event.removed_by_controller' THEN
   RETURN to_jsonb(coalesce(p_context->>'removed_by_user_id','')=coalesce(p_source_user::text,''));
 END IF;
 IF p_fact='entry.source.has_black_organization_trait' THEN
   RETURN to_jsonb(public.private_card_effect_has_trait_v1(
     coalesce(p_context#>'{entry,source}','{}'::jsonb),'黒ずくめの組織'
   ));
 END IF;
 IF p_fact='player.field_or_partner.has_jin_and_vermouth' THEN
   SELECT EXISTS(
     SELECT 1 FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
      WHERE public.private_card_effect_matches_id_v1(e.value,'["1245"]'::jsonb)
     UNION ALL
     SELECT 1 WHERE v_board.partner_mr_card IS NOT NULL
       AND public.private_card_effect_matches_id_v1(v_board.partner_mr_card,'["1245"]'::jsonb)
     UNION ALL
     SELECT 1 FROM jsonb_array_elements(coalesce(v_board.partner_non_mr_cards,'[]'::jsonb)) p(value)
      WHERE public.private_card_effect_matches_id_v1(p.value,'["1245"]'::jsonb)
   ) INTO v_bool;
   RETURN to_jsonb(coalesce(v_bool,false));
 END IF;
 IF p_fact='source.instance_id' THEN
   RETURN to_jsonb(coalesce(p_source_card->>'instance_id',''));
 END IF;$replace$;
    IF strpos(v_def,v_anchor)=0 THEN RAISE EXCEPTION 'Martini fact insertion anchor not found'; END IF;
    EXECUTE replace(v_def,v_anchor,v_replacement);
  END IF;

  v_def := pg_get_functiondef('public.private_card_effect_run_v1(uuid)'::regprocedure);
  IF strpos(v_def,'opponent_turn_end')=0 THEN
    v_anchor := $anchor$'expires_turn_number',(SELECT turn_number FROM public.room_match_states WHERE room_id=p_room_id)$anchor$;
    v_replacement := $replace$'expires_turn_number',(SELECT turn_number + CASE WHEN coalesce(v_step->>'duration','')='opponent_turn_end' THEN 1 ELSE 0 END FROM public.room_match_states WHERE room_id=p_room_id)$replace$;
    IF strpos(v_def,v_anchor)=0 THEN RAISE EXCEPTION 'Martini keyword expiry anchor not found'; END IF;
    EXECUTE replace(v_def,v_anchor,v_replacement);
  END IF;
END
$migration$;

CREATE OR REPLACE FUNCTION public.private_card_effect_queue_field_removal_triggers_v1(
  p_room_id uuid, p_owner_user_id uuid, p_card jsonb
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_catalog jsonb;
  v_def jsonb;
  v_match public.room_match_states%rowtype;
  v_context jsonb;
  v_removed_by_user_id uuid;
  v_keyword jsonb;
BEGIN
  IF p_card IS NULL OR NOT public.private_card_effect_is_character_v1(p_card) THEN RETURN; END IF;
  IF coalesce((p_card->>'dsl_original_abilities_disabled')::boolean,false) THEN RETURN; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN RETURN; END IF;
  SELECT * INTO v_match FROM public.room_match_states WHERE room_id=p_room_id;
  IF NOT FOUND THEN RETURN; END IF;
  SELECT source_user_id INTO v_removed_by_user_id
    FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id LIMIT 1;
  v_context:=jsonb_build_object(
    'turn_number',v_match.turn_number,
    'removed_on_turn_user_id',v_match.current_turn_user_id::text,
    'removed_by_user_id',coalesce(v_removed_by_user_id,p_owner_user_id)::text,
    'source_card',p_card
  );
  SELECT definitions INTO v_catalog
    FROM public.private_card_effect_catalog_v1 WHERE catalog_id='main';

  FOR v_def IN
    SELECT d.value FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb)) d(value)
     WHERE d.value->'trigger'->>'event'='character.removed_from_field'
       AND coalesce(d.value->'trigger'->>'scope','source')='source'
       AND public.private_card_effect_matches_id_v1(p_card,coalesce(d.value->'cardIds','[]'::jsonb))
  LOOP
    IF NOT public.private_card_effect_conditions_match_v1(
      p_room_id,p_owner_user_id,p_owner_user_id,p_card,v_context,'{}'::jsonb,
      coalesce(v_def->'conditions','[]'::jsonb)
    ) THEN CONTINUE; END IF;
    UPDATE public.private_card_effect_runs_v1 SET
      effect_queue=coalesce(effect_queue,'[]'::jsonb)||jsonb_build_array(jsonb_build_object(
        '__definition',v_def,'__actor_user_id',p_owner_user_id,'__source_user_id',p_owner_user_id,
        '__source_instance_id',p_card->>'instance_id','__source_card',p_card,'__context',v_context
      )),updated_at=now()
    WHERE room_id=p_room_id;
  END LOOP;

  -- Temporary ability granted by Jin & Vermouth.
  FOR v_keyword IN
    SELECT k.value FROM jsonb_array_elements(coalesce(p_card->'dsl_keywords','[]'::jsonb)) k(value)
     WHERE k.value->>'keyword'='draw_on_field_removed'
       AND coalesce(nullif(k.value->>'expires_turn_number','')::integer,-1)>=v_match.turn_number
  LOOP
    UPDATE public.private_card_effect_runs_v1 SET
      effect_queue=coalesce(effect_queue,'[]'::jsonb)||jsonb_build_array(jsonb_build_object(
        '__definition',jsonb_build_object(
          'effectId','granted-field-removal-draw',
          'trigger',jsonb_build_object('event','character.removed_from_field','scope','source','timing','after'),
          'steps',jsonb_build_array(jsonb_build_object('op','draw_cards','count',1,'destination','hand'))
        ),
        '__actor_user_id',p_owner_user_id,'__source_user_id',p_owner_user_id,
        '__source_instance_id',p_card->>'instance_id','__source_card',p_card,'__context',v_context
      )),updated_at=now()
    WHERE room_id=p_room_id;
  END LOOP;
END;
$function$;

DO $catalog$
DECLARE v_new jsonb := $definitions$[{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"워커가 자신의 턴 중 자신의 효과로 현장에서 리무브되었습니다. 리무브 에이리어에서 슬립 상태로 다시 등장시키고 1장 드로우할까요?","saveAs":"revive_choice","choices":["yes","no"],"reactionId":"card-0365-vodka-revive-draw"},{"op":"select_cards","max":1,"min":1,"from":"remove_area","when":{"fact":"vars.revive_choice","value":"yes","operator":"equals"},"filter":{"field":"instance_id","value":{"fact":"source.instance_id"},"operator":"equals"},"prompt":"다시 등장시킬 워커를 선택하세요.","saveAs":"return_source","optional":false},{"op":"move_cards","to":"field","from":"return_source","when":{"fact":"vars.revive_choice","value":"yes","operator":"equals"},"rested":true,"entryMethod":"event_effect"},{"op":"draw_cards","when":{"fact":"vars.revive_choice","value":"yes","operator":"equals"},"count":1,"destination":"hand"}],"cardIds":["0365"],"trigger":{"event":"character.removed_from_field","scope":"source","timing":"after"},"effectId":"card-0365-own-turn-own-effect-remove-revive-rested-draw","cardNameJa":"ウォッカ","cardNameKo":"워커","conditions":[{"fact":"player.partner.color","value":"black","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"event.removed_by_controller","value":true,"operator":"equals"}],"reviewNotes":{"sourceText":"【パートナー黒】【自分ターン中】自分の現場にいるこのキャラが自分の能力や効果によってリムーブされたとき、このキャラをリムーブエリアからスリープ状態で登場させてもよい。そうした場合、カードを1枚引く。","interpretation":"자신의 턴 중 자신의 능력이나 효과로 현장에서 리무브된 경우에만 선택 반응을 열며, 수락하면 슬립 상태로 재등장한 뒤 1장 드로우합니다."}},{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"워커가 자신의 턴 중 자신의 효과로 현장에서 리무브되었습니다. 리무브 에이리어에서 슬립 상태로 다시 등장시킬까요?","saveAs":"revive_choice","choices":["yes","no"],"reactionId":"card-0603-vodka-revive"},{"op":"select_cards","max":1,"min":1,"from":"remove_area","when":{"fact":"vars.revive_choice","value":"yes","operator":"equals"},"filter":{"field":"instance_id","value":{"fact":"source.instance_id"},"operator":"equals"},"prompt":"다시 등장시킬 워커를 선택하세요.","saveAs":"return_source","optional":false},{"op":"move_cards","to":"field","from":"return_source","when":{"fact":"vars.revive_choice","value":"yes","operator":"equals"},"rested":true,"entryMethod":"event_effect"}],"cardIds":["0603"],"trigger":{"event":"character.removed_from_field","scope":"source","timing":"after"},"effectId":"card-0603-own-turn-own-effect-remove-revive-rested","cardNameJa":"ウォッカ","cardNameKo":"워커","conditions":[{"fact":"player.partner.color","value":"black","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"event.removed_by_controller","value":true,"operator":"equals"}],"reviewNotes":{"sourceText":"〚突撃〛【パートナー黒】【自分ターン中】自分の現場にいるこのキャラが自分の能力や効果によってリムーブされたとき、このキャラをリムーブエリアからスリープ状態で登場させてもよい。","interpretation":"자신의 턴 중 자신의 능력이나 효과로 현장에서 리무브된 경우에만 선택 반응을 열며, 수락하면 그 워커 자신을 리무브 에이리어에서 슬립 상태로 재등장시킵니다."}},{"steps":[{"op":"select_cards","max":3,"min":3,"from":"evidence_area","filter":{"field":"face_up","value":false,"operator":"equals"},"prompt":"코스트로 자신의 뒷면 증거 3장을 선택해 앞면으로 뒤집으세요.","saveAs":"evidence_to_flip","optional":false},{"op":"flip_evidence","from":"vars.evidence_to_flip","count":3},{"op":"select_cards","max":1,"min":1,"from":"opponent_hand","prompt":"상대는 손패 1장을 선택해 리무브합니다.","saveAs":"opponent_discard","chooser":"opponent","optional":false},{"op":"move_cards","to":"remove_area","from":"opponent_discard"},{"op":"draw_cards","when":{"fact":"vars.opponent_discard.0.card.level","value":6,"operator":"less_than_or_equal"},"count":1,"destination":"hand"}],"cardIds":["0722"],"trigger":{"event":"case.activated_ability","timing":"after"},"effectId":"card-0722-black-impact-solution-activated-discard-opponent-draw","cardNameJa":"ブラックインパクト！","cardNameKo":"블랙 임팩트!","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"opponent.hand.count","value":1,"operator":"greater_than_or_equal"}],"oncePerTurn":true,"reviewNotes":{"sourceText":"【解決編】【宣言】【ターン1】〚裏向きの証拠を3つ表向きにする〛：相手は手札を1枚リムーブする。この効果によって相手がレベル6以下のカードをリムーブした場合、自分はカードを1枚引く。","interpretation":"해결편에서 턴당 1회 선언합니다. 자신의 뒷면 증거 3장을 앞면으로 뒤집은 뒤 상대가 손패 1장을 리무브합니다. 그 카드가 레벨 6 이하일 때만 자신이 1장 드로우합니다."},"activationLabelKo":"턴 1 · 뒷면 증거 3장 공개 · 상대 손패 1장 리무브 · 레벨 6 이하라면 1장 드로우"},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"hand","prompt":"블랙 임팩트!가 해결편이 되었습니다. 리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost"}],"cardIds":["0722"],"trigger":{"event":"case.solution_entered","timing":"after"},"effectId":"card-0722-black-impact-solution-enter-discard-hand","cardNameJa":"ブラックインパクト！","cardNameKo":"블랙 임팩트!","conditions":[],"reviewNotes":{"sourceText":"この事件が解決編になったとき、自分は手札を1枚リムーブする。","interpretation":"사건이 해결편으로 전환되는 순간 손패 1장을 반드시 리무브합니다."}},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge_case","duration":"while_condition_true"}],"cardIds":["0916"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0916-partner-black-charge-case","cardNameJa":"キール","cardNameKo":"키르","conditions":[{"fact":"player.partner.color","value":"black","operator":"equals"}],"continuous":true,"reviewNotes":{"sourceText":"【パートナー黒】〚突撃［事件］〛","interpretation":"흑 파트너 조건이 충족되는 동안 돌격[사건] 키워드를 부여합니다. 일반 돌격과 달리 캐릭터가 아닌 사건을 지정하는 액션만 허용합니다."}},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"black","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"},{"anyOf":[{"field":"status","value":"active","operator":"equals"},{"field":"status","value":"rested","operator":"equals"}]}]},"prompt":"자신의 현장에서 레벨 7 이하 흑 캐릭터 1장을 선택해 스턴시키세요.","saveAs":"stun_target","optional":false,"targetController":"self"},{"op":"stun_cards","target":"vars.stun_target"},{"op":"grant_keyword","target":"vars.stun_target","keyword":"draw_on_field_removed","duration":"opponent_turn_end","displayNameKo":"현장 리무브 시 카드 1장 드로우"}],"cardIds":["1245"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1245-activated-stun-black-level-seven-grant-remove-draw","cardNameJa":"ジン＆ベルモット","cardNameKo":"진&베르무트","conditions":[],"oncePerTurn":true,"reviewNotes":{"sourceText":"【宣言】【ターン1】〚現場にいるレベル7以下の【黒】のアクティブ状態かスリープ状態のキャラを1枚スタンさせる〛：この【宣言】能力のコストによってスタンさせたキャラに、相手のターン終了時まで「【現場リムーブ時】カードを1枚引く。」を与える。この能力はパートナーエリアでも宣言できる。","interpretation":"진&베르무트가 현장 또는 파트너 에이리어에 있을 때 선언할 수 있습니다. 자신의 현장 레벨 7 이하 흑 캐릭터를 스턴시키고, 코스트로 스턴시킨 캐릭터에게 상대 턴 종료까지 현장 리무브 시 1장 드로우 능력을 부여합니다."},"allowPartnerArea":true,"activationLabelKo":"턴 1 · 레벨 7 이하 흑 캐릭터 스턴 · 상대 턴 종료까지 현장 리무브 시 1장 드로우"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":9,"operator":"less_than_or_equal"}]},"prompt":"레벨 9 이하 캐릭터를 최대 1장 선택해 리무브합니다.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1245"],"trigger":{"event":"character.entered_field","scope":"field_watch","timing":"after"},"effectId":"card-1245-own-turn-other-black-organization-enters-remove-level-nine","cardNameJa":"ジン＆ベルモット","cardNameKo":"진&베르무트","conditions":[{"fact":"player.partner.color","value":"black","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"entry.controller_is_source_controller","value":true,"operator":"equals"},{"fact":"entry.source.is_watched_card","value":false,"operator":"equals"},{"fact":"entry.source.has_black_organization_trait","value":true,"operator":"equals"}],"oncePerTurn":true,"reviewNotes":{"sourceText":"【パートナー黒】【自分ターン中】【ターン1】自分の現場にこのキャラ以外の〚特徴［黒ずくめの組織］〛のキャラが登場したとき、レベル9以下のキャラを1枚まで選び、リムーブする。","interpretation":"흑 파트너 조건의 턴당 1회 유발 효과입니다. 자신의 턴 중 자신의 현장에 진&베르무트 이외의 검은 조직 특징 캐릭터가 등장하면, 레벨 9 이하 캐릭터를 최대 1장 선택해 리무브합니다."},"activationLabelKo":"자신의 턴 중 검은 조직 캐릭터 등장 시 레벨 9 이하 리무브"},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"black","operator":"equals"},{"field":"instance_id","value":{"fact":"source.instance_id"},"operator":"not_equals"}]},"prompt":"자신의 현장에서 베르무트 이외의 흑 캐릭터를 최대 1장 선택해 리무브할 수 있습니다.","saveAs":"black_cost","optional":true,"targetController":"self"},{"op":"move_cards","to":"remove_area","from":"black_cost","when":{"fact":"vars.black_cost.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":1,"min":0,"from":"both_fields","when":{"fact":"vars.black_cost.count","value":0,"operator":"greater_than"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"status","value":"rested","operator":"equals"},{"field":"level","value":{"fact":"vars.black_cost.0.card.level"},"operator":"less_than_or_equal"}]},"prompt":"리무브한 흑 캐릭터의 레벨 이하인 슬립 상태 캐릭터를 최대 1장 선택해 리무브합니다.","saveAs":"rested_target","optional":true},{"op":"move_cards","to":"remove_area","from":"rested_target","when":{"fact":"vars.rested_target.count","value":0,"operator":"greater_than"}}],"cardIds":["1249"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1249-activated-sacrifice-black-remove-rested-at-level","cardNameJa":"ベルモット","cardNameKo":"베르무트","conditions":[],"oncePerTurn":false,"reviewNotes":{"sourceText":"【宣言】【スリープ】：自分の現場にいるこのキャラ以外の【黒】のキャラを1枚リムーブしてもよい。そうした場合、リムーブしたキャラのレベル以下のレベルのスリープ状態のキャラを1枚まで選び、リムーブする。","interpretation":"효과 발동 캐릭터를 슬립시키는 것이 코스트입니다. 이후 자신의 다른 흑 캐릭터를 선택해 리무브할 수 있고, 실제로 리무브했을 때만 그 캐릭터 레벨 이하의 슬립 캐릭터를 최대 1장 리무브합니다."},"activationLabelKo":"슬립 · 흑 캐릭터 리무브 · 그 레벨 이하 슬립 캐릭터 리무브"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":8,"operator":"less_than_or_equal"}]},"prompt":"레벨 8 이하 캐릭터를 최대 1장 선택해 리무브합니다.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1249"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1249-on-entry-remove-character-level-eight","cardNameJa":"ベルモット","cardNameKo":"베르무트","conditions":[{"fact":"player.partner.color","value":"black","operator":"equals"}],"reviewNotes":{"sourceText":"【パートナー黒】【登場時】レベル8以下のキャラを1枚まで選び、リムーブする。","interpretation":"흑 파트너 조건. 등장 시 레벨 8 이하 캐릭터를 최대 1장 선택해 리무브합니다."}},{"steps":[{"op":"set_mislead_value","value":1}],"cardIds":["1254"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1254-on-entry-set-mislead-one","cardNameJa":"火傷の男","cardNameKo":"화상을 입은 남자","conditions":[],"reviewNotes":{"sourceText":"〚ミスリード1〛（相手の推理に対し、スリープさせることでLP－1する）","interpretation":"미스리드 1을 카드의 미스리드 수치로 설정합니다."}},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"cardIds":["1254"],"trigger":{"event":"character.removed_from_field","scope":"source","timing":"after"},"effectId":"card-1254-own-turn-own-effect-remove-draw","cardNameJa":"火傷の男","cardNameKo":"화상을 입은 남자","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"event.removed_by_controller","value":true,"operator":"equals"}],"reviewNotes":{"sourceText":"【自分ターン中】自分の現場にいるこのキャラが自分の能力や効果によってリムーブされたとき、カードを1枚引く。","interpretation":"자신의 턴 중, 자신의 능력 또는 효과를 발동한 플레이어가 이 카드의 컨트롤러와 같을 때 현장에서 리무브되면 1장 드로우합니다."}},{"steps":[{"op":"offer_reaction","when":{"fact":"player.field_or_partner.has_jin_and_vermouth","value":false,"operator":"equals"},"actor":"controller","prompt":"다음 중 하나를 선택하세요. 자신의 현장 또는 파트너 에이리어에 진&베르무트가 있다면 두 효과를 순서대로 모두 수행합니다.","saveAs":"mode","choices":["캐릭터 슬립 후 1장 드로우","흑 캐릭터를 리무브하고 캐릭터 연쇄 리무브"],"reactionId":"card-1256-select-event-mode"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","when":{"anyOf":[{"fact":"player.field_or_partner.has_jin_and_vermouth","value":true,"operator":"equals"},{"fact":"vars.mode","value":"캐릭터 슬립 후 1장 드로우","operator":"equals"}]},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"status","value":"active","operator":"equals"}]},"prompt":"슬립시킬 캐릭터를 최대 1장 선택하세요.","saveAs":"rest_target","optional":true},{"op":"rest_cards","when":{"anyOf":[{"fact":"player.field_or_partner.has_jin_and_vermouth","value":true,"operator":"equals"},{"fact":"vars.mode","value":"캐릭터 슬립 후 1장 드로우","operator":"equals"}]},"target":"vars.rest_target"},{"op":"draw_cards","when":{"anyOf":[{"fact":"player.field_or_partner.has_jin_and_vermouth","value":true,"operator":"equals"},{"fact":"vars.mode","value":"캐릭터 슬립 후 1장 드로우","operator":"equals"}]},"count":1,"destination":"hand"},{"op":"select_cards","max":1,"min":0,"from":"field","when":{"anyOf":[{"fact":"player.field_or_partner.has_jin_and_vermouth","value":true,"operator":"equals"},{"fact":"vars.mode","value":"흑 캐릭터를 리무브하고 캐릭터 연쇄 리무브","operator":"equals"}]},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"black","operator":"equals"}]},"prompt":"자신의 현장에서 리무브할 흑 캐릭터를 최대 1장 선택하세요.","saveAs":"black_cost","optional":true,"targetController":"self"},{"op":"move_cards","to":"remove_area","from":"black_cost","when":{"fact":"vars.black_cost.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":1,"min":0,"from":"both_fields","when":{"fact":"vars.black_cost.count","value":0,"operator":"greater_than"},"filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"리무브할 캐릭터를 최대 1장 선택하세요.","saveAs":"first_remove","optional":true},{"op":"move_cards","to":"remove_area","from":"first_remove","when":{"fact":"vars.first_remove.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":1,"min":0,"from":"both_fields","when":{"fact":"vars.black_cost.count","value":0,"operator":"greater_than"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"status","value":"rested","operator":"equals"}]},"prompt":"리무브할 슬립 상태 캐릭터를 최대 1장 선택하세요.","saveAs":"rested_remove","optional":true},{"op":"move_cards","to":"remove_area","from":"rested_remove","when":{"fact":"vars.rested_remove.count","value":0,"operator":"greater_than"}}],"cardIds":["1256"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-1256-event-black-and-black-choose-one-or-both","cardNameJa":"「黒と黒が混ざっても…黒にしかならねぇよ…」","cardNameKo":"검정과 검정이 섞여도… 검정밖에 더 되겠어…","conditions":[],"reviewNotes":{"sourceText":"以下から1つ選んで行う。自分の現場かパートナーエリアに〚カード名［ジン＆ベルモット］〛がいる場合、代わりに2つとも行う。（上から順に行う）・キャラを1枚まで選び、スリープさせる。カードを1枚引く。・自分の現場にいる【黒】のキャラを1枚リムーブしてもよい。そうした場合、キャラを1枚まで選び、リムーブし、スリープ状態のキャラを1枚まで選び、リムーブする。","interpretation":"진&베르무트가 자신의 현장 또는 파트너 에이리어에 있으면 두 효과를 순서대로 모두 수행합니다. 없으면 반응 선택으로 둘 중 하나를 고릅니다. 두 번째 효과는 자신의 현장 흑 캐릭터를 실제로 리무브한 경우에만 후속 제거를 진행합니다."}}]$definitions$::jsonb;
BEGIN
  UPDATE public.private_card_effect_catalog_v1 c
     SET definitions=coalesce(c.definitions,'[]'::jsonb) ||
       coalesce((
         SELECT jsonb_agg(d.value)
           FROM jsonb_array_elements(v_new) d(value)
          WHERE NOT EXISTS (
            SELECT 1 FROM jsonb_array_elements(coalesce(c.definitions,'[]'::jsonb)) old(value)
             WHERE old.value->>'effectId'=d.value->>'effectId'
          )
       ),'[]'::jsonb),
       updated_at=now()
   WHERE catalog_id='main';
  IF NOT FOUND THEN RAISE EXCEPTION 'Main card-effect catalog was not found'; END IF;
END
$catalog$;

DO $mapping$
DECLARE v_def text; v_anchor text; v_replacement text;
BEGIN
  v_def := pg_get_functiondef('public.get_private_card_effect_activations_v1(uuid)'::regprocedure);
  IF strpos(v_def,'B06105P')=0 THEN
    v_anchor := $anchor$ ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
   v_case_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
 ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_board.event_rule_code,'')='police_academy_1164' THEN$anchor$;
    v_replacement := $replace$ ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
   v_case_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
 ELSIF v_case_key IN ('B06105P','B06105','0722') THEN
   v_case_id:='0722'; v_case_name:='블랙 임팩트!';
 ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_board.event_rule_code,'')='police_academy_1164' THEN$replace$;
    IF strpos(v_def,v_anchor)=0 THEN RAISE EXCEPTION 'Human case activation map anchor not found'; END IF;
    EXECUTE replace(v_def,v_anchor,v_replacement);
  END IF;

  v_def := pg_get_functiondef('public.get_private_ai_card_effect_activations_v1(uuid,uuid)'::regprocedure);
  IF strpos(v_def,'B06105P')=0 THEN
    v_anchor := $anchor$ ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
   v_case_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
 ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_board.event_rule_code,'')='police_academy_1164' THEN$anchor$;
    v_replacement := $replace$ ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
   v_case_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
 ELSIF v_case_key IN ('B06105P','B06105','0722') THEN
   v_case_id:='0722'; v_case_name:='블랙 임팩트!';
 ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_board.event_rule_code,'')='police_academy_1164' THEN$replace$;
    IF strpos(v_def,v_anchor)=0 THEN RAISE EXCEPTION 'AI case activation map anchor not found'; END IF;
    EXECUTE replace(v_def,v_anchor,v_replacement);
  END IF;

  v_def := pg_get_functiondef('public.perform_private_turn_action_v2(uuid,text,jsonb)'::regprocedure);
  IF strpos(v_def,'B06105P')=0 THEN
    v_anchor := $anchor$ ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
       v_case_internal_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
     ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_new_board.event_rule_code,'')='police_academy_1164' THEN$anchor$;
    v_replacement := $replace$ ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
       v_case_internal_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
     ELSIF v_case_key IN ('B06105P','B06105','0722') THEN
       v_case_internal_id:='0722'; v_case_name:='블랙 임팩트!';
     ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_new_board.event_rule_code,'')='police_academy_1164' THEN$replace$;
    IF strpos(v_def,v_anchor)=0 THEN RAISE EXCEPTION 'Case solution-enter hook anchor not found'; END IF;
    EXECUTE replace(v_def,v_anchor,v_replacement);
  END IF;
END
$mapping$;
