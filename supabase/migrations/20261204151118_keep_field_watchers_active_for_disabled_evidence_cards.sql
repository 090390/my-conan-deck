CREATE OR REPLACE FUNCTION public.private_card_effect_queue_evidence_removed_triggers_v1(p_room_id uuid, p_owner_user_id uuid, p_card jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_catalog jsonb;
  v_def jsonb;
  v_match public.room_match_states%rowtype;
  v_watch_board public.room_player_turn_boards%rowtype;
  v_watch_card jsonb;
  v_context jsonb;
  v_turn integer;
  v_removed_by uuid;
  v_effect_id text;
  v_scope text;
  v_existing jsonb;
  v_used jsonb;
  v_watch_actor uuid;
BEGIN
  IF p_card IS NULL OR nullif(p_card->>'instance_id','') IS NULL THEN RETURN; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 r WHERE r.room_id=p_room_id) THEN RETURN; END IF;
  SELECT * INTO v_match FROM public.room_match_states m WHERE m.room_id=p_room_id;
  IF NOT FOUND THEN RETURN; END IF;
  SELECT r.source_user_id INTO v_removed_by FROM public.private_card_effect_runs_v1 r
    WHERE r.room_id=p_room_id LIMIT 1;
  v_turn:=v_match.turn_number;
  v_context:=jsonb_build_object(
    'turn_number',v_turn,'source_area','evidence_area',
    'evidence_owner_user_id',p_owner_user_id::text,
    'removed_by_user_id',coalesce(v_removed_by,p_owner_user_id)::text,
    'source_card',p_card
  );
  SELECT c.definitions INTO v_catalog FROM public.private_card_effect_catalog_v1 c WHERE c.catalog_id='main';

  FOR v_def IN
    SELECT d.value FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb)) d(value)
    WHERE d.value->'trigger'->>'event'='evidence.card_removed'
      AND NOT coalesce((d.value->>'continuous')::boolean,false)
  LOOP
    v_effect_id:=v_def->>'effectId';
    v_scope:=coalesce(v_def->'trigger'->>'scope','source');

    IF v_scope='field_watch' THEN
      IF NOT coalesce((p_card->>'dsl_original_abilities_disabled')::boolean,false)
         AND public.private_card_effect_matches_id_v1(p_card,coalesce(v_def->'cardIds','[]'::jsonb))
         AND public.private_card_effect_conditions_match_v1(
           p_room_id,p_owner_user_id,p_owner_user_id,p_card,v_context,
           '{}'::jsonb,coalesce(v_def->'conditions','[]'::jsonb)
         ) THEN
        v_existing:=public.private_card_effect_get_card_v1(p_room_id,p_owner_user_id,p_card->>'instance_id');
        v_used:=coalesce(v_existing->'dsl_effect_uses',p_card->'dsl_effect_uses','[]'::jsonb);
        IF NOT coalesce((v_def->>'oncePerTurn')::boolean,false)
           OR NOT EXISTS(
             SELECT 1 FROM jsonb_array_elements(v_used) u(value)
             WHERE u.value->>'effect_id'=v_effect_id
               AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_turn
           ) THEN
          IF coalesce((v_def->>'oncePerTurn')::boolean,false) AND v_existing IS NOT NULL THEN
            v_used:=v_used||jsonb_build_array(jsonb_build_object('effect_id',v_effect_id,'turn_number',v_turn));
            PERFORM public.private_card_effect_patch_card_v1(
              p_room_id,p_owner_user_id,p_card->>'instance_id',jsonb_build_object('dsl_effect_uses',v_used)
            );
          END IF;
          UPDATE public.private_card_effect_runs_v1 SET
            effect_queue=coalesce(effect_queue,'[]'::jsonb)||jsonb_build_array(jsonb_build_object(
              '__definition',v_def,'__actor_user_id',p_owner_user_id,'__source_user_id',p_owner_user_id,
              '__source_instance_id',p_card->>'instance_id','__source_card',p_card,'__context',v_context
            )),updated_at=now()
          WHERE room_id=p_room_id;
        END IF;
      END IF;

      FOR v_watch_board IN SELECT * FROM public.room_player_turn_boards b WHERE b.room_id=p_room_id LOOP
        v_watch_actor:=v_watch_board.user_id;
        FOR v_watch_card IN
          SELECT e.value FROM jsonb_array_elements(coalesce(v_watch_board.field_cards,'[]'::jsonb)) e(value)
          WHERE NOT coalesce((e.value->>'dsl_original_abilities_disabled')::boolean,false)
            AND public.private_card_effect_matches_id_v1(e.value,coalesce(v_def->'cardIds','[]'::jsonb))
          UNION ALL
          SELECT v_watch_board.partner_mr_card
          WHERE v_watch_board.partner_mr_card IS NOT NULL
            AND coalesce((v_def->>'allowPartnerArea')::boolean,false)
            AND NOT coalesce((v_watch_board.partner_mr_card->>'dsl_original_abilities_disabled')::boolean,false)
            AND public.private_card_effect_matches_id_v1(v_watch_board.partner_mr_card,coalesce(v_def->'cardIds','[]'::jsonb))
          UNION ALL
          SELECT p.value FROM jsonb_array_elements(coalesce(v_watch_board.partner_non_mr_cards,'[]'::jsonb)) p(value)
          WHERE coalesce((v_def->>'allowPartnerArea')::boolean,false)
            AND NOT coalesce((p.value->>'dsl_original_abilities_disabled')::boolean,false)
            AND public.private_card_effect_matches_id_v1(p.value,coalesce(v_def->'cardIds','[]'::jsonb))
        LOOP
          IF NOT public.private_card_effect_conditions_match_v1(
            p_room_id,v_watch_actor,v_watch_actor,v_watch_card,v_context,
            '{}'::jsonb,coalesce(v_def->'conditions','[]'::jsonb)
          ) THEN CONTINUE; END IF;
          IF coalesce((v_def->>'oncePerTurn')::boolean,false) THEN
            v_existing:=public.private_card_effect_get_card_v1(p_room_id,v_watch_actor,v_watch_card->>'instance_id');
            IF v_existing IS NULL THEN CONTINUE; END IF;
            v_used:=coalesce(v_existing->'dsl_effect_uses','[]'::jsonb);
            IF EXISTS(
              SELECT 1 FROM jsonb_array_elements(v_used) u(value)
              WHERE u.value->>'effect_id'=v_effect_id
                AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_turn
            ) THEN CONTINUE; END IF;
            v_used:=v_used||jsonb_build_array(jsonb_build_object('effect_id',v_effect_id,'turn_number',v_turn));
            PERFORM public.private_card_effect_patch_card_v1(
              p_room_id,v_watch_actor,v_watch_card->>'instance_id',jsonb_build_object('dsl_effect_uses',v_used)
            );
          END IF;
          UPDATE public.private_card_effect_runs_v1 SET
            effect_queue=coalesce(effect_queue,'[]'::jsonb)||jsonb_build_array(jsonb_build_object(
              '__definition',v_def,'__actor_user_id',v_watch_actor,'__source_user_id',v_watch_actor,
              '__source_instance_id',v_watch_card->>'instance_id','__source_card',v_watch_card,'__context',v_context
            )),updated_at=now()
          WHERE room_id=p_room_id;
        END LOOP;
      END LOOP;
    ELSE
      IF coalesce((p_card->>'dsl_original_abilities_disabled')::boolean,false)
         OR NOT public.private_card_effect_matches_id_v1(p_card,coalesce(v_def->'cardIds','[]'::jsonb)) THEN CONTINUE; END IF;
      IF NOT public.private_card_effect_conditions_match_v1(
        p_room_id,p_owner_user_id,p_owner_user_id,p_card,v_context,'{}'::jsonb,
        coalesce(v_def->'conditions','[]'::jsonb)
      ) THEN CONTINUE; END IF;
      IF coalesce((v_def->>'oncePerTurn')::boolean,false) THEN
        v_existing:=public.private_card_effect_get_card_v1(p_room_id,p_owner_user_id,p_card->>'instance_id');
        v_used:=coalesce(v_existing->'dsl_effect_uses',p_card->'dsl_effect_uses','[]'::jsonb);
        IF EXISTS(
          SELECT 1 FROM jsonb_array_elements(v_used) u(value)
          WHERE u.value->>'effect_id'=v_effect_id
            AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_turn
        ) THEN CONTINUE; END IF;
        IF v_existing IS NOT NULL THEN
          v_used:=v_used||jsonb_build_array(jsonb_build_object('effect_id',v_effect_id,'turn_number',v_turn));
          PERFORM public.private_card_effect_patch_card_v1(
            p_room_id,p_owner_user_id,p_card->>'instance_id',jsonb_build_object('dsl_effect_uses',v_used)
          );
        END IF;
      END IF;
      UPDATE public.private_card_effect_runs_v1 SET
        effect_queue=coalesce(effect_queue,'[]'::jsonb)||jsonb_build_array(jsonb_build_object(
          '__definition',v_def,'__actor_user_id',p_owner_user_id,'__source_user_id',p_owner_user_id,
          '__source_instance_id',p_card->>'instance_id','__source_card',p_card,'__context',v_context
        )),updated_at=now()
      WHERE room_id=p_room_id;
    END IF;
  END LOOP;
END;
$function$;