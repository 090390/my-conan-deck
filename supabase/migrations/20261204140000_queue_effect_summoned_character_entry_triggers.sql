
-- Effect summons must dispatch the same character.entered_field triggers as
-- manual play and Next Hint. This queues source effects and field-watch effects
-- while the current effect run is resolving, without starting a nested run.

CREATE OR REPLACE FUNCTION public.private_card_effect_queue_field_entry_triggers_v1(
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
  v_board public.room_player_turn_boards%rowtype;
  v_watch_board public.room_player_turn_boards%rowtype;
  v_watch_card jsonb;
  v_context jsonb;
  v_existing jsonb;
  v_used jsonb;
  v_turn integer;
  v_first_entry boolean;
  v_scope text;
  v_effect_id text;
  v_watch_actor uuid;
BEGIN
  IF p_card IS NULL OR NOT public.private_card_effect_is_character_v1(p_card) THEN RETURN; END IF;
  IF coalesce((p_card->>'dsl_original_abilities_disabled')::boolean,false) THEN RETURN; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN RETURN; END IF;

  SELECT * INTO v_match FROM public.room_match_states WHERE room_id=p_room_id;
  IF NOT FOUND THEN RETURN; END IF;
  SELECT * INTO v_board FROM public.room_player_turn_boards
   WHERE room_id=p_room_id AND user_id=p_owner_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;

  v_turn:=v_match.turn_number;
  v_first_entry:=v_board.first_character_entered_this_turn IS NULL;
  IF v_first_entry THEN
    UPDATE public.room_player_turn_boards
       SET first_character_entered_this_turn=p_card->>'instance_id',updated_at=now()
     WHERE room_id=p_room_id AND user_id=p_owner_user_id;
  END IF;

  v_context:=jsonb_build_object(
    'entry',jsonb_build_object(
      'method',coalesce(nullif(p_card->>'entry_method',''),'event_effect'),
      'is_first_character_this_turn',v_first_entry,
      'source',p_card,
      'controller_user_id',p_owner_user_id::text
    ),
    'source_card',p_card,
    'turn_number',v_turn
  );

  SELECT definitions INTO v_catalog
    FROM public.private_card_effect_catalog_v1 WHERE catalog_id='main';

  FOR v_def IN
    SELECT d.value
      FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb)) d(value)
     WHERE d.value->'trigger'->>'event'='character.entered_field'
       AND coalesce((d.value->>'continuous')::boolean,false)=false
  LOOP
    v_effect_id:=v_def->>'effectId';
    v_scope:=coalesce(v_def->'trigger'->>'scope','source');

    IF v_scope='field_watch' THEN
      FOR v_watch_board IN
        SELECT * FROM public.room_player_turn_boards
         WHERE room_id=p_room_id
      LOOP
        v_watch_actor:=v_watch_board.user_id;
        FOR v_watch_card IN
          SELECT e.value
            FROM jsonb_array_elements(coalesce(v_watch_board.field_cards,'[]'::jsonb)) e(value)
           WHERE NOT coalesce((e.value->>'dsl_original_abilities_disabled')::boolean,false)
             AND public.private_card_effect_matches_id_v1(e.value,coalesce(v_def->'cardIds','[]'::jsonb))
          UNION ALL
          SELECT v_watch_board.partner_mr_card
           WHERE v_watch_board.partner_mr_card IS NOT NULL
             AND coalesce((v_def->>'allowPartnerArea')::boolean,false)
             AND NOT coalesce((v_watch_board.partner_mr_card->>'dsl_original_abilities_disabled')::boolean,false)
             AND public.private_card_effect_matches_id_v1(v_watch_board.partner_mr_card,coalesce(v_def->'cardIds','[]'::jsonb))
          UNION ALL
          SELECT p.value
            FROM jsonb_array_elements(coalesce(v_watch_board.partner_non_mr_cards,'[]'::jsonb)) p(value)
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
              p_room_id,v_watch_actor,v_watch_card->>'instance_id',
              jsonb_build_object('dsl_effect_uses',v_used)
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
      IF NOT public.private_card_effect_matches_id_v1(p_card,coalesce(v_def->'cardIds','[]'::jsonb)) THEN
        CONTINUE;
      END IF;
      IF NOT public.private_card_effect_conditions_match_v1(
        p_room_id,p_owner_user_id,p_owner_user_id,p_card,v_context,
        '{}'::jsonb,coalesce(v_def->'conditions','[]'::jsonb)
      ) THEN CONTINUE; END IF;

      IF coalesce((v_def->>'oncePerTurn')::boolean,false) THEN
        v_existing:=public.private_card_effect_get_card_v1(p_room_id,p_owner_user_id,p_card->>'instance_id');
        IF v_existing IS NULL THEN CONTINUE; END IF;
        v_used:=coalesce(v_existing->'dsl_effect_uses','[]'::jsonb);
        IF EXISTS(
          SELECT 1 FROM jsonb_array_elements(v_used) u(value)
           WHERE u.value->>'effect_id'=v_effect_id
             AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_turn
        ) THEN CONTINUE; END IF;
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
  END LOOP;
END;
$function$;

DO $patch$
DECLARE
  v_def text;
  v_anchor text;
  v_replacement text;
BEGIN
  v_def:=pg_get_functiondef('public.private_card_effect_move_card_v1(uuid,uuid,text,jsonb,text,uuid)'::regprocedure);
  v_anchor:=$anchor$UPDATE public.room_player_turn_boards SET field_cards=coalesce(field_cards,'[]'::jsonb)||jsonb_build_array(v_card||jsonb_build_object(
     'rested',coalesce((v_card->>'rested')::boolean,false),
     'status',coalesce(v_card->>'status',CASE WHEN coalesce((v_card->>'rested')::boolean,false) THEN 'rested' ELSE 'active' END),
     'summoned_this_turn',true,'ap_bonus',0,'entry_method',coalesce(v_card->>'entry_method','event_effect'))),updated_at=now()
     WHERE room_id=p_room_id AND user_id=v_target_user;$anchor$;
  v_replacement:=v_anchor||$insert$
   IF EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id)
      AND public.private_card_effect_is_character_v1(v_card) THEN
     PERFORM public.private_card_effect_queue_field_entry_triggers_v1(p_room_id,v_target_user,v_card);
   END IF;$insert$;
  IF strpos(v_def,'private_card_effect_queue_field_entry_triggers_v1')=0 THEN
    IF strpos(v_def,v_anchor)=0 THEN RAISE EXCEPTION 'Field-entry trigger insertion anchor not found'; END IF;
    EXECUTE replace(v_def,v_anchor,v_replacement);
  END IF;
END
$patch$;
