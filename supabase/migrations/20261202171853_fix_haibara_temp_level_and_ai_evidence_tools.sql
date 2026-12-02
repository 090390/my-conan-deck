-- Keep temporary level changes and their bookkeeping in sync at turn end.
DO $patch$
DECLARE
  v_definition text;
  v_old text;
BEGIN
  SELECT pg_get_functiondef('public.perform_private_turn_action_v2_legacy(uuid,text,jsonb)'::regprocedure)
    INTO v_definition;

  v_old := $old$jsonb_agg(e.value || jsonb_build_object('ap_bonus',0,'level_bonus',0) order by e.ordinality)$old$;
  IF position(v_old in v_definition)=0 THEN
    RAISE EXCEPTION 'Could not locate the legacy turn-end field reset to patch';
  END IF;
  v_definition := replace(v_definition, v_old,
    $new$jsonb_agg((e.value - 'dsl_temporary_level_bonus') || jsonb_build_object('ap_bonus',0,'level_bonus',0) order by e.ordinality)$new$);

  v_old := $old$case when coalesce(nullif(e.value->>'level_bonus','')::integer,0) <> 0
          then e.value || jsonb_build_object('level_bonus',0)
          else e.value
        end order by e.ordinality$old$;
  IF position(v_old in v_definition)=0 THEN
    RAISE EXCEPTION 'Could not locate the legacy manual-level cleanup to patch';
  END IF;
  v_definition := replace(v_definition, v_old,
    $new$case when coalesce(nullif(e.value->>'level_bonus','')::integer,0) <> 0
                    or coalesce(nullif(e.value->>'dsl_temporary_level_bonus','')::integer,0) <> 0
          then (e.value - 'dsl_temporary_level_bonus') || jsonb_build_object('level_bonus',0)
          else e.value
        end order by e.ordinality$new$);

  v_old := $old$where coalesce(nullif(e.value->>'level_bonus','')::integer,0) <> 0
      );$old$;
  IF position(v_old in v_definition)=0 THEN
    RAISE EXCEPTION 'Could not locate the legacy level cleanup predicate to patch';
  END IF;
  v_definition := replace(v_definition, v_old,
    $new$where coalesce(nullif(e.value->>'level_bonus','')::integer,0) <> 0
           or coalesce(nullif(e.value->>'dsl_temporary_level_bonus','')::integer,0) <> 0
      );$new$);

  EXECUTE v_definition;
END
$patch$;

-- Guard against pre-existing corrupted state where level_bonus was already reset
-- to zero but its temporary delta (for example -4) survived the prior turn end.
DO $patch$
DECLARE
  v_definition text;
  v_old text;
BEGIN
  SELECT pg_get_functiondef('public.perform_private_turn_action_v2(uuid,text,jsonb)'::regprocedure)
    INTO v_definition;

  v_old := $old$coalesce(nullif(e.value->>'level_bonus','')::numeric,0)-coalesce(nullif(e.value->>'dsl_temporary_level_bonus','')::numeric,0),$old$;
  IF position(v_old in v_definition)=0 THEN
    RAISE EXCEPTION 'Could not locate field-card begin-turn level restoration to patch';
  END IF;
  v_definition := replace(v_definition, v_old,
    $new$CASE WHEN coalesce(nullif(e.value->>'level_bonus','')::numeric,0)=0 THEN 0
            ELSE coalesce(nullif(e.value->>'level_bonus','')::numeric,0)-coalesce(nullif(e.value->>'dsl_temporary_level_bonus','')::numeric,0) END,$new$);

  v_old := $old$coalesce(nullif(b.partner_mr_card->>'level_bonus','')::numeric,0)-coalesce(nullif(b.partner_mr_card->>'dsl_temporary_level_bonus','')::numeric,0),$old$;
  IF position(v_old in v_definition)=0 THEN
    RAISE EXCEPTION 'Could not locate partner-MR begin-turn level restoration to patch';
  END IF;
  v_definition := replace(v_definition, v_old,
    $new$CASE WHEN coalesce(nullif(b.partner_mr_card->>'level_bonus','')::numeric,0)=0 THEN 0
            ELSE coalesce(nullif(b.partner_mr_card->>'level_bonus','')::numeric,0)-coalesce(nullif(b.partner_mr_card->>'dsl_temporary_level_bonus','')::numeric,0) END,$new$);

  EXECUTE v_definition;
END
$patch$;

CREATE OR REPLACE FUNCTION public.remove_private_opponent_top_evidence_v1(p_room_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_ai_user_id uuid;
  v_match public.room_match_states%rowtype;
  v_game public.room_player_game_states%rowtype;
  v_evidence jsonb;
  v_remaining jsonb;
  v_removed jsonb;
  v_evidence_count integer;
  v_remove_count integer;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION '로그인이 필요합니다.';
  END IF;

  SELECT b.ai_user_id INTO v_ai_user_id
  FROM public.private_ai_battles b
  WHERE b.room_id=p_room_id AND b.human_user_id=v_user
  FOR UPDATE;
  IF v_ai_user_id IS NULL THEN
    RAISE EXCEPTION '상대 증거 제거는 AI 대전에서만 사용할 수 있습니다.';
  END IF;

  SELECT * INTO v_match
  FROM public.room_match_states m
  WHERE m.room_id=p_room_id
  FOR UPDATE;
  IF NOT FOUND OR v_match.phase<>'playing' OR v_match.game_over THEN
    RAISE EXCEPTION '진행 중인 AI 대전에서만 상대 증거를 제거할 수 있습니다.';
  END IF;
  IF v_match.pending_action IS NOT NULL
     OR EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 r WHERE r.room_id=p_room_id) THEN
    RAISE EXCEPTION '진행 중인 카드 효과나 응답을 먼저 완료해 주세요.';
  END IF;
  IF EXISTS(SELECT 1 FROM public.room_deck_peeks p WHERE p.room_id=p_room_id) THEN
    RAISE EXCEPTION '현재 덱을 살펴보는 중입니다. 먼저 되돌려 주세요.';
  END IF;

  SELECT * INTO v_game
  FROM public.room_player_game_states gs
  WHERE gs.room_id=p_room_id AND gs.user_id=v_ai_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'AI의 증거 에이리어를 찾을 수 없습니다.';
  END IF;

  v_evidence:=coalesce(v_game.evidence_cards,'[]'::jsonb);
  v_evidence_count:=jsonb_array_length(v_evidence);
  IF v_evidence_count<1 THEN
    RAISE EXCEPTION '제거할 상대 증거가 없습니다.';
  END IF;

  -- Evidence is stored oldest-first; the last array element is the visible top card.
  v_removed:=v_evidence->(v_evidence_count-1);
  SELECT coalesce(jsonb_agg(e.value ORDER BY e.ordinality),'[]'::jsonb)
    INTO v_remaining
  FROM jsonb_array_elements(v_evidence) WITH ORDINALITY e(value,ordinality)
  WHERE e.ordinality<v_evidence_count;

  UPDATE public.room_player_game_states gs
  SET evidence_cards=v_remaining,
      remove_cards=coalesce(gs.remove_cards,'[]'::jsonb)||jsonb_build_array(v_removed),
      updated_at=now()
  WHERE gs.room_id=p_room_id AND gs.user_id=v_ai_user_id
  RETURNING jsonb_array_length(coalesce(gs.remove_cards,'[]'::jsonb)) INTO v_remove_count;

  UPDATE public.room_player_turn_boards b
  SET evidence_count=v_evidence_count-1,
      remove_count=coalesce(v_remove_count,0),
      updated_at=now()
  WHERE b.room_id=p_room_id AND b.user_id=v_ai_user_id;

  UPDATE public.room_match_states m
  SET state_version=m.state_version+1,
      last_action_label='상대 증거 에이리어 맨 위 카드 1장을 AI의 리무브 에이리어로 이동했습니다.'
  WHERE m.room_id=p_room_id;

  RETURN public.get_private_turn_state_v2(p_room_id);
END
$function$;

REVOKE ALL ON FUNCTION public.remove_private_opponent_top_evidence_v1(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_private_opponent_top_evidence_v1(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_private_ai_field_entry_effect_candidates_v1(
  p_room_id uuid,
  p_ai_user_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
  v_battle public.private_ai_battles%rowtype;
  v_match public.room_match_states%rowtype;
  v_board public.room_player_turn_boards%rowtype;
  v_game public.room_player_game_states%rowtype;
  v_catalog jsonb;
  v_card jsonb;
  v_definition jsonb;
  v_method text;
  v_context jsonb;
  v_candidates jsonb:='[]'::jsonb;
  v_all_cards jsonb;
  v_character_count integer:=0;
  v_low_cost_count integer:=0;
  v_low_cost_ratio numeric:=0;
BEGIN
  SELECT * INTO v_battle
  FROM public.private_ai_battles b
  WHERE b.room_id=p_room_id AND b.ai_user_id=p_ai_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'AI 대전 정보를 찾을 수 없습니다.';
  END IF;

  SELECT * INTO v_match
  FROM public.room_match_states m
  WHERE m.room_id=p_room_id AND m.phase='playing' AND NOT m.game_over;
  IF NOT FOUND OR v_match.current_turn_user_id IS DISTINCT FROM p_ai_user_id
     OR coalesce(v_match.turn_step,'')<>'main'
     OR v_match.pending_action IS NOT NULL
     OR EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 r WHERE r.room_id=p_room_id) THEN
    RETURN jsonb_build_object(
      'candidates','[]'::jsonb,
      'cost_profile',jsonb_build_object('low_cost_deck',false,'character_count',0,'low_cost_character_count',0,'low_cost_ratio',0)
    );
  END IF;

  SELECT * INTO v_board
  FROM public.room_player_turn_boards b
  WHERE b.room_id=p_room_id AND b.user_id=p_ai_user_id;
  SELECT * INTO v_game
  FROM public.room_player_game_states g
  WHERE g.room_id=p_room_id AND g.user_id=p_ai_user_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'candidates','[]'::jsonb,
      'cost_profile',jsonb_build_object('low_cost_deck',false,'character_count',0,'low_cost_character_count',0,'low_cost_ratio',0)
    );
  END IF;

  SELECT c.definitions INTO v_catalog
  FROM public.private_card_effect_catalog_v1 c
  WHERE c.catalog_id='main';

  FOREACH v_method IN ARRAY ARRAY['manual','next_hint']::text[] LOOP
    FOR v_card IN
      SELECT h.value
      FROM jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) h(value)
      WHERE public.private_card_effect_is_character_v1(h.value)
    LOOP
      v_context:=jsonb_build_object(
        'entry',jsonb_build_object(
          'method',v_method,
          'is_first_character_this_turn',v_board.first_character_entered_this_turn IS NULL,
          'source',v_card,
          'controller_user_id',p_ai_user_id::text
        ),
        'turn_number',v_match.turn_number
      );

      FOR v_definition IN
        SELECT d.value
        FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb)) d(value)
        WHERE d.value->'trigger'->>'event'='character.entered_field'
          AND public.private_card_effect_matches_id_v1(v_card,coalesce(d.value->'cardIds','[]'::jsonb))
          AND NOT coalesce((d.value->>'continuous')::boolean,false)
      LOOP
        IF public.private_card_effect_conditions_match_v1(
          p_room_id,p_ai_user_id,p_ai_user_id,v_card,v_context,'{}'::jsonb,
          coalesce(v_definition->'conditions','[]'::jsonb)
        ) THEN
          v_candidates:=v_candidates||jsonb_build_array(jsonb_build_object(
            'source_instance_id',v_card->>'instance_id',
            'effect_id',v_definition->>'effectId',
            'entry_method',v_method,
            'definition',v_definition
          ));
        END IF;
      END LOOP;
    END LOOP;
  END LOOP;

  v_all_cards:=coalesce(v_game.deck_order,'[]'::jsonb)
    ||coalesce(v_game.hand,'[]'::jsonb)
    ||coalesce(v_game.file_cards,'[]'::jsonb)
    ||coalesce(v_game.evidence_cards,'[]'::jsonb)
    ||coalesce(v_game.remove_cards,'[]'::jsonb)
    ||coalesce(v_board.field_cards,'[]'::jsonb);

  SELECT
    count(*) FILTER (
      WHERE public.private_card_effect_is_character_v1(x.card)
    )::integer,
    count(*) FILTER (
      WHERE public.private_card_effect_is_character_v1(x.card)
        AND public.private_card_effect_level_v1(x.card)<=4
    )::integer
  INTO v_character_count,v_low_cost_count
  FROM (
    SELECT DISTINCT ON (coalesce(e.value->>'instance_id',e.value::text)) e.value AS card
    FROM jsonb_array_elements(v_all_cards) e(value)
    ORDER BY coalesce(e.value->>'instance_id',e.value::text)
  ) x;

  v_low_cost_ratio:=CASE WHEN v_character_count>0
    THEN round(v_low_cost_count::numeric/v_character_count::numeric,3)
    ELSE 0 END;

  RETURN jsonb_build_object(
    'candidates',v_candidates,
    'cost_profile',jsonb_build_object(
      'low_cost_deck',v_character_count>=10 AND v_low_cost_count>=10 AND v_low_cost_ratio>=0.65,
      'character_count',v_character_count,
      'low_cost_character_count',v_low_cost_count,
      'low_cost_ratio',v_low_cost_ratio
    )
  );
END
$function$;

REVOKE ALL ON FUNCTION public.get_private_ai_field_entry_effect_candidates_v1(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_private_ai_field_entry_effect_candidates_v1(uuid,uuid) TO authenticated, service_role;
