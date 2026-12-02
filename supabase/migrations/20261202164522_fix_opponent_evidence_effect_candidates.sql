-- Fix opponent_evidence candidate enumeration for ID:0704 and other opponent-evidence selectors.
-- The candidate loop is shared with opponent_remove_area so both opponent zones
-- are returned as selectable cards before a card-effect selection step is queued.
CREATE OR REPLACE FUNCTION public.private_card_effect_get_candidates_v1(p_room_id uuid, p_actor uuid, p_source_user uuid, p_from text, p_filter jsonb, p_target_controller text, p_unique_by text, p_vars jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
 v_out jsonb:='[]'::jsonb; v_data jsonb; v_wrapped jsonb; v_card jsonb; v_owner uuid; v_zone text;
 v_board public.room_player_turn_boards%rowtype; v_game public.room_player_game_states%rowtype;
 v_rp record; e record; v_attachment jsonb; v_name text; v_seen_names text[]:='{}'::text[]; v_path text[]; v_host_eligible boolean;
BEGIN
 IF p_from='hand_or_attachment' THEN
   SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=p_actor;
   v_owner:=p_actor; v_zone:='hand';
   FOR e IN SELECT value FROM jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) LOOP
     v_card:=e.value;
     IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_card,v_owner,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
       v_out:=v_out||jsonb_build_array(jsonb_build_object('instance_id',v_card->>'instance_id','owner_user_id',v_owner,'zone',v_zone,'card',v_card));
     END IF;
   END LOOP;
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   FOR e IN SELECT value FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) LOOP
     v_card:=e.value;
     FOR v_attachment IN SELECT value FROM jsonb_array_elements(
      coalesce(v_card->'set_cards','[]'::jsonb)||coalesce(v_card->'under_cards','[]'::jsonb)||coalesce(v_card->'stacked_cards','[]'::jsonb)
    ) LOOP
       IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_attachment,p_actor,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
         v_out:=v_out||jsonb_build_array(jsonb_build_object(
           'instance_id',v_attachment->>'instance_id','owner_user_id',p_actor,'zone','attachment',
           'parent_instance_id',v_card->>'instance_id','attached_to_instance_id',v_card->>'instance_id','card',v_attachment));
       END IF;
     END LOOP;
   END LOOP;
   RETURN v_out;
 END IF;
 IF p_from='both_fields' THEN
   FOR v_rp IN SELECT user_id FROM public.room_players WHERE room_id=p_room_id ORDER BY seat LOOP
     SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_rp.user_id;
     FOR e IN SELECT value FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) LOOP
       v_card:=e.value;
       IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_card,v_rp.user_id,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
         v_out:=v_out||jsonb_build_array(jsonb_build_object(
           'instance_id',v_card->>'instance_id','owner_user_id',v_rp.user_id,'zone','field','card',v_card));
       END IF;
     END LOOP;
   END LOOP;
   RETURN v_out;
 END IF;
 IF p_from='opponent_hand' THEN
   SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id<>p_actor ORDER BY seat LIMIT 1;
   v_owner:=v_game.user_id; v_zone:='hand';
   FOR e IN SELECT value FROM jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) LOOP
     v_card:=e.value;
     IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_card,v_owner,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
       v_out:=v_out||jsonb_build_array(jsonb_build_object('instance_id',v_card->>'instance_id','owner_user_id',v_owner,'zone',v_zone,'card',v_card));
     END IF;
   END LOOP;
   RETURN v_out;
 END IF;
 IF p_from IN ('attached_cards','heiji_green_police_attachments') THEN
   FOR v_rp IN SELECT user_id FROM public.room_players WHERE room_id=p_room_id AND user_id=p_actor LOOP
     SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_rp.user_id;
     FOR e IN SELECT value FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) LOOP
       v_card:=e.value;
       v_host_eligible:=public.private_card_effect_is_character_v1(v_card) AND (
         public.private_card_effect_name_matches_v1(v_card,'服部平次')
         OR (public.private_card_effect_color_v1(v_card)='green'
           AND (public.private_card_effect_has_trait_v1(v_card,'警察')
             OR public.private_card_effect_has_trait_v1(v_card,'police')))
       );
       IF p_from='heiji_green_police_attachments' AND NOT v_host_eligible THEN CONTINUE; END IF;
       FOR v_attachment IN SELECT value FROM jsonb_array_elements(
         coalesce(v_card->'set_cards','[]'::jsonb)||coalesce(v_card->'under_cards','[]'::jsonb)||coalesce(v_card->'stacked_cards','[]'::jsonb)
       ) LOOP
         IF p_from='heiji_green_police_attachments'
            AND coalesce(nullif(v_attachment->>'face_up','')::boolean,false) THEN CONTINUE; END IF;
         IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_attachment,v_rp.user_id,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
           v_out:=v_out||jsonb_build_array(jsonb_build_object(
             'instance_id',v_attachment->>'instance_id','owner_user_id',v_rp.user_id,'zone','attachment',
             'parent_instance_id',v_card->>'instance_id','attached_to_instance_id',v_card->>'instance_id','card',v_attachment));
         END IF;
       END LOOP;
     END LOOP;
   END LOOP;
   RETURN v_out;
 END IF;
IF p_from='opponent_evidence' THEN
   SELECT * INTO v_game FROM public.room_player_game_states
   WHERE room_id=p_room_id AND user_id<>p_actor ORDER BY seat LIMIT 1;
   v_data:=coalesce(v_game.evidence_cards,'[]'::jsonb);
   v_owner:=v_game.user_id; v_zone:='evidence_area';
 ELSIF p_from='opponent_remove_area' THEN
   SELECT * INTO v_game FROM public.room_player_game_states
   WHERE room_id=p_room_id AND user_id<>p_actor ORDER BY seat LIMIT 1;
   v_data:=coalesce(v_game.remove_cards,'[]'::jsonb);
   v_owner:=v_game.user_id; v_zone:='remove_area';
 END IF;

 -- Both opponent-owned card zones share the candidate filtering loop.
 -- Previously this loop was nested only under opponent_remove_area, leaving
 -- opponent_evidence with an empty candidate list and auto-skipping selection.
 IF p_from IN ('opponent_evidence','opponent_remove_area') THEN
   FOR e IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
     v_card:=e.value;
     IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_card,v_owner,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
       v_name:=CASE WHEN p_unique_by='level' THEN public.private_card_effect_level_v1(v_card)::text ELSE lower(public.private_card_effect_name_v1(v_card)) END;
       IF p_unique_by IS NULL OR NOT(v_name=ANY(v_seen_names)) THEN
         v_out:=v_out||jsonb_build_array(jsonb_build_object('instance_id',v_card->>'instance_id','owner_user_id',v_owner,'zone',v_zone,'card',v_card));
         IF p_unique_by IN ('card_name','level') THEN v_seen_names:=array_append(v_seen_names,v_name); END IF;
       END IF;
     END IF;
   END LOOP;
   RETURN v_out;
 END IF;

 IF p_from IN ('deck','hand','remove_area','evidence_area') THEN
   SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=p_actor;
   v_data:=CASE p_from WHEN 'deck' THEN coalesce(v_game.deck_order,'[]'::jsonb) WHEN 'hand' THEN coalesce(v_game.hand,'[]'::jsonb)
     WHEN 'remove_area' THEN coalesce(v_game.remove_cards,'[]'::jsonb) ELSE coalesce(v_game.evidence_cards,'[]'::jsonb) END;
   v_owner:=p_actor; v_zone:=p_from;
   FOR e IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
     v_card:=e.value;
     IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_card,v_owner,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
       v_name:=CASE WHEN p_unique_by='level' THEN public.private_card_effect_level_v1(v_card)::text ELSE lower(public.private_card_effect_name_v1(v_card)) END;
       IF p_unique_by IS NULL OR NOT(v_name=ANY(v_seen_names)) THEN
         v_out:=v_out||jsonb_build_array(jsonb_build_object('instance_id',v_card->>'instance_id','owner_user_id',v_owner,'zone',v_zone,'card',v_card));
         IF p_unique_by IN ('card_name','level') THEN v_seen_names:=array_append(v_seen_names,v_name); END IF;
       END IF;
     END IF;
   END LOOP;
   RETURN v_out;
 END IF;
 IF p_from LIKE 'vars.%' OR p_from NOT IN ('field','opponent_field','partner_area','source_character') THEN
   v_path:=string_to_array(CASE WHEN p_from LIKE 'vars.%' THEN substr(p_from,6) ELSE p_from END,'.');
   v_data:=p_vars #> v_path;
   FOR e IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
     v_card:=coalesce(e.value->'card',e.value);
     v_owner:=coalesce(nullif(e.value->>'owner_user_id','')::uuid,p_actor);
     v_zone:=coalesce(e.value->>'zone','variable');
     IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_card,v_owner,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
       v_name:=CASE WHEN p_unique_by='level' THEN public.private_card_effect_level_v1(v_card)::text ELSE lower(public.private_card_effect_name_v1(v_card)) END;
       IF p_unique_by IS NULL OR NOT(v_name=ANY(v_seen_names)) THEN
         v_out:=v_out||jsonb_build_array(jsonb_build_object('instance_id',v_card->>'instance_id','owner_user_id',v_owner,'zone',v_zone,'card',v_card));
         IF p_unique_by IN ('card_name','level') THEN v_seen_names:=array_append(v_seen_names,v_name); END IF;
       END IF;
     END IF;
   END LOOP;
   RETURN v_out;
 END IF;

 FOR v_rp IN SELECT user_id FROM public.room_players WHERE room_id=p_room_id
 LOOP
   IF p_from='opponent_field' AND v_rp.user_id=p_actor THEN CONTINUE; END IF;
   IF p_from='field' AND p_target_controller IS DISTINCT FROM 'any' AND v_rp.user_id<>p_actor THEN CONTINUE; END IF;
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_rp.user_id;
   IF p_from='partner_area' THEN
     IF v_board.partner_mr_card IS NOT NULL THEN
       v_card:=v_board.partner_mr_card;
       IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_card,v_rp.user_id,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
         v_out:=v_out||jsonb_build_array(jsonb_build_object('instance_id',v_card->>'instance_id','owner_user_id',v_rp.user_id,'zone','partner_area','card',v_card));
       END IF;
     END IF;
     CONTINUE;
   END IF;
   FOR e IN SELECT value FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) LOOP
     v_card:=e.value;
     IF public.private_card_effect_filter_matches_with_vars_v1(p_room_id,v_card,v_rp.user_id,p_source_user,p_filter,coalesce(p_vars,'{}'::jsonb)) THEN
       v_name:=CASE WHEN p_unique_by='level' THEN public.private_card_effect_level_v1(v_card)::text ELSE lower(public.private_card_effect_name_v1(v_card)) END;
       IF p_unique_by IS NULL OR NOT(v_name=ANY(v_seen_names)) THEN
         v_out:=v_out||jsonb_build_array(jsonb_build_object('instance_id',v_card->>'instance_id','owner_user_id',v_rp.user_id,'zone','field','card',v_card));
         IF p_unique_by IN ('card_name','level') THEN v_seen_names:=array_append(v_seen_names,v_name); END IF;
       END IF;
     END IF;
   END LOOP;
 END LOOP;
 RETURN v_out;
END
$function$;
