
-- The AI must acknowledge public deck removals even when its own deck is the source.
-- Both seats confirm the revealed cards before the deck owner moves them to the remove area.
CREATE OR REPLACE FUNCTION public.perform_private_ai_turn_action_v1(p_room_id uuid, p_action text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_battle public.private_ai_battles%rowtype;
  v_match public.room_match_states%rowtype;
  v_old_sub text := current_setting('request.jwt.claim.sub', true);
  v_old_claims text := current_setting('request.jwt.claims', true);
  v_result jsonb;
begin
  select * into v_battle from public.private_ai_battles
  where room_id = p_room_id;
  if not found then raise exception 'AI 대전 정보를 찾을 수 없습니다.'; end if;

  if p_action not in (
    'begin_turn','place_files','play_character','play_event','next_hint_take_file',
    'next_hint','cancel_next_hint','partner_assist','partner_deduce','end_turn',
    'declare_contact','attack_evidence','guard_with_character','decline_guard',
    'guard_contact_with_character','decline_contact_guard','contact_use_cutin',
    'contact_pass_cutin','contact_use_disguise','resolve_mislead','pass_mislead',
    'resolve_evidence_attack','acknowledge_evidence_remove','acknowledge_culprits_crime',
    'acknowledge_hand_reveal','acknowledge_deck_remove','acknowledge_file_remove',
    'acknowledge_shared_deck_peek','finish_event','solve_case','declare_solution',
    'rest_partner_manual','refresh_deck','return_deck_peek','share_deck_peek_card',
    'take_deck_peek_card','remove_deck_peek_card','shuffle_deck','card_effect_continue','activate_card_effect','activate_case_effect','investigate'
  ) then
    raise exception 'AI 대전에서 허용되지 않은 행동입니다.';
  end if;

  select * into v_match from public.room_match_states
  where room_id = p_room_id for update;
  if not found or v_match.game_over then
    raise exception '이미 종료된 AI 대전입니다.';
  end if;

  if cardinality(coalesce(v_match.cancel_requested_by, '{}'::uuid[])) > 0 then
    raise exception 'AI 대전은 중도 종료 응답을 기다리는 동안 일시 중지되어 있습니다.';
  end if;

  if v_match.current_turn_user_id is distinct from v_battle.ai_user_id
    and coalesce(v_match.pending_action ->> 'target_user_id', '') <> v_battle.ai_user_id::text
    and coalesce(v_match.pending_action ->> 'next_responder_user_id', '') <> v_battle.ai_user_id::text
    and coalesce(v_match.pending_action ->> 'initiator_user_id', '') <> v_battle.ai_user_id::text and coalesce(v_match.pending_action ->> 'chooser_user_id', '') <> v_battle.ai_user_id::text
    
and NOT (
   p_action = CASE coalesce(v_match.pending_action->>'type','')
     WHEN 'deck_remove_reveal' THEN 'acknowledge_deck_remove'
     WHEN 'file_remove_reveal' THEN 'acknowledge_file_remove'
     WHEN 'culprits_crime_reveal' THEN 'acknowledge_culprits_crime'
     WHEN 'hand_reveal' THEN 'acknowledge_hand_reveal'
     WHEN 'evidence_remove_reveal' THEN 'acknowledge_evidence_remove'
     ELSE ''
   END
   AND NOT (coalesce(v_match.pending_action->'acknowledged_user_ids','[]'::jsonb)
     @> jsonb_build_array(v_battle.ai_user_id::text))
 )
 and NOT (
  (
    p_action='activate_card_effect'
    AND EXISTS (
      SELECT 1
      FROM public.private_card_effect_catalog_v1 c
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(c.definitions,'[]'::jsonb)) d(value)
      JOIN public.room_player_turn_boards b ON b.room_id=p_room_id AND b.user_id=v_battle.ai_user_id
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
      WHERE c.catalog_id='main'
        AND d.value->>'effectId'=p_payload->>'effect_id'
        AND d.value->>'activationTiming'='any'
        AND e.value->>'instance_id'=p_payload->>'source_instance_id'
        AND public.private_card_effect_matches_id_v1(e.value,coalesce(d.value->'cardIds','[]'::jsonb))
        AND (
          public.private_card_effect_is_active_v1(e.value)
          OR (
            NOT coalesce((d.value->>'requiresActiveSource')::boolean,false)
            AND (
              (
                (
                  coalesce((d.value->>'allowRestedSource')::boolean,false)
                  OR EXISTS (
                    SELECT 1 FROM jsonb_array_elements(coalesce(d.value->'steps','[]'::jsonb)) step(value)
                    WHERE step.value->>'op'='ready_source_character'
                  )
                )
                AND (
                  coalesce((e.value->>'rested')::boolean,false)
                  OR lower(coalesce(e.value->>'status','')) IN ('rested','sleep','slumber','sleeping','슬립')
                )
                AND NOT (
                  coalesce((e.value->>'stunned')::boolean,false)
                  OR coalesce((e.value->>'stun')::boolean,false)
                  OR coalesce((e.value->>'is_stunned')::boolean,false)
                  OR lower(coalesce(e.value->>'status','')) IN ('stunned','stun','스턴')
                )
              )
              OR (
                coalesce((d.value->>'allowStunnedSource')::boolean,false)
                AND (
                  coalesce((e.value->>'stunned')::boolean,false)
                  OR coalesce((e.value->>'stun')::boolean,false)
                  OR coalesce((e.value->>'is_stunned')::boolean,false)
                  OR lower(coalesce(e.value->>'status','')) IN ('stunned','stun','스턴')
                )
              )
            )
          )
        )
    )
  )
  OR (
    p_action='investigate'
    AND EXISTS (
      SELECT 1
      FROM public.room_player_turn_boards b
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
      WHERE b.room_id=p_room_id AND b.user_id=v_battle.ai_user_id
        AND e.value->>'instance_id'=p_payload->>'instance_id'
        AND public.private_card_effect_is_active_v1(e.value)
        AND EXISTS (
          SELECT 1
          FROM jsonb_array_elements(
            coalesce(e.value->'dsl_keywords','[]'::jsonb)
            || coalesce(e.value->'dsl_continuous_keywords','[]'::jsonb)
          ) k(value)
          WHERE lower(coalesce(k.value->>'keyword',k.value#>>'{}',''))
            IN ('haya','swift','신속','질풍','疾風')
        )
    )
  )
) then

    raise exception '현재 AI가 행동할 차례가 아닙니다.';
  end if;

  perform set_config('request.jwt.claim.sub', v_battle.ai_user_id::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_battle.ai_user_id::text,
    'role', 'authenticated',
    'email', 'conan-tcg-ai-bot@my-conan-deck.invalid'
  )::text, true);

  IF p_action='begin_turn' THEN
    -- Keep status reset, draw, and file placement inside one AI action/RPC.
    v_result := public.perform_private_turn_action_v2(
      p_room_id, 'begin_turn', coalesce(p_payload, '{}'::jsonb)
    );
    IF coalesce(v_result->>'turn_step','')='file' THEN
      v_result := public.perform_private_turn_action_v2(
        p_room_id, 'place_files', '{}'::jsonb
      );
    END IF;
  ELSE
    v_result := public.perform_private_turn_action_v2(
      p_room_id, p_action, coalesce(p_payload, '{}'::jsonb)
    );
  END IF;

  perform set_config('request.jwt.claim.sub', coalesce(v_old_sub, ''), true);
  perform set_config('request.jwt.claims', coalesce(v_old_claims, ''), true);
  return v_result;
exception when others then
  perform set_config('request.jwt.claim.sub', coalesce(v_old_sub, ''), true);
  perform set_config('request.jwt.claims', coalesce(v_old_claims, ''), true);
  raise;
end;
$function$
;

-- Wake up any AI battles that were already waiting on the AI acknowledgement.
update public.room_match_states m
set state_version = m.state_version + 1,
    last_action_label = 'AI 확인 권한 수정이 적용되었습니다. 공개된 덱 리무브를 다시 확인합니다.'
where m.phase = 'playing'
  and not m.game_over
  and m.pending_action ->> 'type' = 'deck_remove_reveal'
  and exists (
    select 1
    from public.private_ai_battles b
    where b.room_id = m.room_id
      and b.ai_user_id::text = m.pending_action ->> 'source_user_id'
      and not coalesce(m.pending_action -> 'acknowledged_user_ids', '[]'::jsonb)
        @> jsonb_build_array(b.ai_user_id::text)
  );
