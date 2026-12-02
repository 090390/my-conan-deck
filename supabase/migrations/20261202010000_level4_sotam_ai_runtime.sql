BEGIN;

CREATE OR REPLACE FUNCTION public.private_card_effect_fact_v1(p_room_id uuid, p_actor uuid, p_source_user uuid, p_source_card jsonb, p_context jsonb, p_vars jsonb, p_fact text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
 v_match public.room_match_states%rowtype; v_game public.room_player_game_states%rowtype;
 v_board public.room_player_turn_boards%rowtype; v_other_game public.room_player_game_states%rowtype;
 v_cards jsonb; v_result jsonb; v_kw text; v_path text[]; v_bool boolean; v_count integer;
 v_trait text; v_level integer;
BEGIN
 SELECT * INTO v_match FROM public.room_match_states WHERE room_id=p_room_id;
 SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=p_actor;
 SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
 IF p_fact='player.file.count' THEN
   -- FILE conditions count the partner card when it has been assisted this turn.
   RETURN to_jsonb(coalesce(v_board.file_count,0)
     + CASE WHEN coalesce(v_board.partner_assist_used,false) THEN 1 ELSE 0 END);
 END IF;
 IF p_fact='player.deployable_level' THEN
   RETURN to_jsonb(coalesce(v_board.file_count,0) + CASE WHEN coalesce(v_board.partner_assist_used,false) THEN 1 ELSE 0 END);
 END IF;
 SELECT * INTO v_other_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id<>p_actor ORDER BY seat LIMIT 1;
 IF p_fact='player.hand.count' THEN RETURN to_jsonb(jsonb_array_length(coalesce(v_game.hand,'[]'::jsonb))); END IF;
 IF p_fact='player.field.character.count' THEN
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
   WHERE public.private_card_effect_is_character_v1(e.value);
   RETURN to_jsonb(v_count);
 END IF;
 IF p_fact='opponent.hand.count' THEN RETURN to_jsonb(jsonb_array_length(coalesce(v_other_game.hand,'[]'::jsonb))); END IF;
 IF p_fact='player.deck.count' THEN RETURN to_jsonb(jsonb_array_length(coalesce(v_game.deck_order,'[]'::jsonb))); END IF;
 IF p_fact='player.partner.color' THEN RETURN to_jsonb(public.private_card_effect_partner_color_v1(p_room_id,p_actor)); END IF;
 IF p_fact='turn.is_source_controller_turn' THEN RETURN to_jsonb(v_match.current_turn_user_id=p_source_user); END IF;
 IF p_fact='turn.is_opponent_turn' THEN RETURN to_jsonb(v_match.current_turn_user_id IS DISTINCT FROM p_source_user); END IF;
 IF p_fact='entry.method' THEN RETURN coalesce(p_context#>'{entry,method}','null'::jsonb); END IF;
 IF p_fact='entry.is_first_character_this_turn' THEN RETURN coalesce(p_context#>'{entry,is_first_character_this_turn}','false'::jsonb); END IF;
 IF p_fact='entry.source.level' THEN RETURN to_jsonb(public.private_card_effect_level_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb))); END IF;
 IF p_fact='entry.source.card_type' THEN RETURN coalesce(p_context#>'{entry,source,card_type}',p_context#>'{entry,source,type}','null'::jsonb); END IF;
 IF p_fact='player.evidence.facedown_count' THEN
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(v_game.evidence_cards,'[]'::jsonb)) e(value)
   WHERE NOT coalesce(nullif(e.value->>'face_up','')::boolean,false);
   RETURN to_jsonb(v_count);
 END IF;
 IF p_fact='player.case_phase' THEN
   RETURN to_jsonb(coalesce(v_board.case_phase,'incident'));
 END IF;
 IF p_fact='source.instance_id' THEN
   RETURN to_jsonb(coalesce(p_source_card->>'instance_id',''));
 END IF;
 IF p_fact='entry.source.card_name' THEN
   RETURN to_jsonb(public.private_card_effect_name_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb)));
 END IF;
 IF p_fact='entry.source.instance_id' THEN
   RETURN coalesce(p_context#>'{entry,source,instance_id}','null'::jsonb);
 END IF;
 IF p_fact='entry.controller_is_source_controller' THEN
   RETURN to_jsonb(coalesce(p_context#>>'{entry,controller_user_id}',p_source_user::text)=p_source_user::text);
 END IF;
 IF p_fact='contact.source.ap' THEN
   IF p_context#>'{contact,source_ap}' IS NOT NULL THEN
     RETURN p_context#>'{contact,source_ap}';
   ELSIF nullif(p_context#>>'{contact,attacker_user_id}','')::uuid=p_source_user THEN
     RETURN to_jsonb(coalesce(nullif(p_context#>>'{contact,attacker_ap}','')::numeric,0));
   ELSE
     RETURN to_jsonb(coalesce(nullif(p_context#>>'{contact,target_ap}','')::numeric,0));
   END IF;
 END IF;
 IF p_fact='contact.target.ap' THEN
   IF p_context#>'{contact,target_ap}' IS NOT NULL THEN
     RETURN p_context#>'{contact,target_ap}';
   ELSIF nullif(p_context#>>'{contact,attacker_user_id}','')::uuid=p_source_user THEN
     RETURN to_jsonb(coalesce(nullif(p_context#>>'{contact,target_ap}','')::numeric,0));
   ELSE
     RETURN to_jsonb(coalesce(nullif(p_context#>>'{contact,attacker_ap}','')::numeric,0));
   END IF;
 END IF;
 IF p_fact='source.status' THEN
   RETURN to_jsonb(coalesce(p_source_card->>'status',CASE WHEN coalesce((p_source_card->>'rested')::boolean,false) THEN 'rested' ELSE 'active' END));
 END IF;
 IF p_fact='source.is_active' THEN RETURN to_jsonb(public.private_card_effect_is_active_v1(p_source_card)); END IF;
 IF p_fact='source.under_cards.count' THEN
   RETURN to_jsonb(jsonb_array_length(coalesce(p_source_card->'stacked_cards',p_source_card->'under_cards','[]'::jsonb)));
 END IF;
 IF p_fact LIKE 'entry.source.has_trait.%' THEN
   v_trait:=substr(p_fact,length('entry.source.has_trait.')+1);
   RETURN to_jsonb(public.private_card_effect_has_trait_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb),v_trait));
 END IF;
 IF p_fact='entry.source.color' THEN
   RETURN to_jsonb(public.private_card_effect_color_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb)));
 END IF;
 IF p_fact LIKE 'source.has_keyword.%' THEN
   v_kw:=substr(p_fact,length('source.has_keyword.')+1);
   RETURN to_jsonb(public.private_card_effect_has_keyword_v1(p_source_card,v_kw));
 END IF;
 IF p_fact LIKE 'player.field.count_trait.%' THEN
   v_trait:=substr(p_fact,length('player.field.count_trait.')+1);
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
   WHERE public.private_card_effect_is_character_v1(e.value)
     AND public.private_card_effect_has_trait_v1(e.value,v_trait);
   RETURN to_jsonb(coalesce(v_count,0));
 END IF;
 IF p_fact LIKE 'player.field.count_distinct_name_level_trait.%' THEN
   v_kw:=substr(p_fact,length('player.field.count_distinct_name_level_trait.')+1);
   v_level:=split_part(v_kw,'.',1)::integer;
   v_trait:=substr(v_kw,length(split_part(v_kw,'.',1))+2);
   SELECT count(DISTINCT lower(regexp_replace(public.private_card_effect_name_v1(e.value),'[[:space:]]','','g')))::integer
     INTO v_count
   FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
   WHERE public.private_card_effect_is_character_v1(e.value)
     AND public.private_card_effect_level_v1(e.value)=v_level
     AND public.private_card_effect_has_trait_v1(e.value,v_trait);
   RETURN to_jsonb(coalesce(v_count,0));
 END IF;
 IF p_fact='player.field.has_card_name' THEN RETURN 'null'::jsonb; END IF;
 IF p_fact='player.remove_area.count_matching_trait' THEN RETURN 'null'::jsonb; END IF;
 IF p_fact LIKE 'player.field.has_keyword.%' THEN
   v_kw := substr(p_fact,length('player.field.has_keyword.')+1);
   SELECT EXISTS(
     SELECT 1 FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
     WHERE public.private_card_effect_has_keyword_v1(e.value,v_kw)
   ) INTO v_bool;
   RETURN to_jsonb(v_bool);
 END IF;
  IF p_fact LIKE 'vars.%.has_rarity_mr' THEN
   v_path := string_to_array(substr(p_fact,6),'.');
   v_path := v_path[1:array_length(v_path,1)-1];
   v_cards := p_vars #> v_path;
   RETURN to_jsonb(EXISTS(
     SELECT 1
     FROM jsonb_array_elements(coalesce(v_cards,'[]'::jsonb)) e(value)
     CROSS JOIN LATERAL (SELECT coalesce(e.value->'card',e.value) AS card) c
     WHERE upper(coalesce(
       c.card->>'rarity',
       c.card->>'rarity_code',
       c.card#>>'{sourceData,rarity}',
       c.card#>>'{raw,rarity}',
       ''
     )) IN ('MR','MRP')
   ));
 END IF;
 IF p_fact LIKE 'vars.%' THEN 
   v_path := string_to_array(substr(p_fact,6),'.');
   IF array_length(v_path,1)>1 AND v_path[array_length(v_path,1)]='count' THEN
     v_path := v_path[1:array_length(v_path,1)-1];
     v_result := p_vars #> v_path;
     IF jsonb_typeof(v_result)='array' THEN RETURN to_jsonb(jsonb_array_length(v_result)); END IF;
     IF jsonb_typeof(v_result)='object' THEN RETURN to_jsonb((SELECT count(*) FROM jsonb_object_keys(v_result))); END IF;
     RETURN to_jsonb(0);
   END IF;
   IF p_fact LIKE 'vars.%.has_level_at_least_8' THEN
     v_path := string_to_array(substr(p_fact,6),'.');
     v_path := v_path[1:array_length(v_path,1)-1];
     v_cards := p_vars #> v_path;
     RETURN to_jsonb(EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(v_cards,'[]'::jsonb)) e(value)
       WHERE public.private_card_effect_level_v1(coalesce(e.value->'card',e.value))>=8));
   END IF;
   RETURN coalesce(p_vars #> v_path,'null'::jsonb);
 END IF;
 RETURN 'null'::jsonb;
END
$function$
;

CREATE OR REPLACE FUNCTION public.private_card_effect_run_v1(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
 v_run public.private_card_effect_runs_v1%rowtype;
 v_def jsonb; v_step jsonb; v_op text; v_from text; v_to text; v_save text; v_path text[];
 v_vars jsonb; v_data jsonb; v_options jsonb; v_selected jsonb; v_remaining jsonb; v_ordered jsonb;
 v_item jsonb; v_card jsonb; v_wrapper jsonb; v_current jsonb; v_patch jsonb; v_pending jsonb; v_waiting jsonb;
 v_game public.room_player_game_states%rowtype; v_board public.room_player_turn_boards%rowtype;
 v_match public.room_match_states%rowtype; v_owner uuid; v_source_user uuid; v_target_owner uuid;
 v_i integer; v_j integer; v_n integer; v_examined integer; v_matched boolean; v_found boolean;
 v_ids text[]; v_selected_ids text[]; v_effect_id text; v_turn integer; v_amount integer; v_ack_required jsonb; v_ack_ids jsonb; v_ack_user uuid; v_ai_user_id uuid; v_new_ap numeric; v_is_stunned boolean;
 v_keyword text; v_deck jsonb; v_seen jsonb; v_match_filter jsonb; v_name text; v_trait text; v_match_count integer;
 v_entry jsonb; v_effect_context jsonb; v_effect_source_card jsonb; v_effect_source_instance_id text;
 v_min_select integer; v_max_select integer;
 v_old_sub text := current_setting('request.jwt.claim.sub', true);
 v_old_claims text := current_setting('request.jwt.claims', true); v_required_switch integer;
 v_contact_user uuid; v_contact_instance text; v_contact_attacker_user uuid; v_contact_attacker_instance text;
BEGIN
 SELECT * INTO v_run FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id FOR UPDATE;
 IF NOT FOUND THEN RETURN; END IF;
 IF v_run.waiting IS NOT NULL THEN RETURN; END IF;

 LOOP
   SELECT * INTO v_run FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id FOR UPDATE;
   IF NOT FOUND THEN RETURN; END IF;

   IF v_run.effect_index >= jsonb_array_length(coalesce(v_run.effect_queue,'[]'::jsonb)) THEN
     v_effect_context:=coalesce(v_run.context,'{}'::jsonb);
     PERFORM public.private_card_effect_move_event_to_remove_v1(
       p_room_id,v_run.source_user_id,v_run.source_instance_id
     );
     DELETE FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id;
     UPDATE public.room_match_states
       SET pending_action=CASE WHEN pending_action->>'type' LIKE 'card_effect_%' THEN
             CASE WHEN coalesce((v_effect_context->>'clear_resume_pending')::boolean,false)
                    THEN NULL ELSE v_effect_context->'resume_pending' END
           ELSE pending_action END,
           state_version=state_version+1,
           last_action_label=CASE WHEN coalesce((v_effect_context->>'clear_resume_pending')::boolean,false)
             THEN '소년탐정단 컷인으로 컨택 대상 캐릭터가 리무브되어 컨택이 종료되었습니다.'
             ELSE '카드 효과 처리가 완료되었습니다.' END
       WHERE room_id=p_room_id;
     IF coalesce((v_effect_context->>'resume_contact_after_effect')::boolean,false)
        AND NOT coalesce((v_effect_context->>'clear_resume_pending')::boolean,false)
        AND v_effect_context->'resume_pending' IS NOT NULL THEN
       PERFORM public.resolve_private_character_contact(p_room_id,v_effect_context->'resume_pending');
       v_target_owner:=nullif(v_effect_context#>>'{contact,attacker_user_id}','')::uuid;
       v_card:=coalesce(v_effect_context#>'{contact,attacker_card}','{}'::jsonb);
       IF v_target_owner IS NOT NULL AND v_card IS NOT NULL THEN
         PERFORM public.private_card_effect_start_event_v1(
           p_room_id,v_target_owner,v_target_owner,v_card,'character.acted',
           jsonb_build_object('turn_number',(SELECT turn_number FROM public.room_match_states WHERE room_id=p_room_id),
             'entry',jsonb_build_object('action_type','attack_character')),
           NULL,false
         );
       END IF;
     END IF;
     RETURN;
   END IF;

   v_entry:=v_run.effect_queue->v_run.effect_index;
   v_def:=coalesce(v_entry->'__definition',v_entry);
   v_owner:=coalesce(nullif(v_entry->>'__actor_user_id','')::uuid,v_run.actor_user_id);
   v_source_user:=coalesce(nullif(v_entry->>'__source_user_id','')::uuid,v_run.source_user_id);
   v_effect_source_instance_id:=coalesce(v_entry->>'__source_instance_id',v_run.source_instance_id);
   v_effect_context:=coalesce(v_entry->'__context',v_run.context);
   v_effect_source_card:=coalesce(v_entry->'__source_card',v_effect_context->'source_card','{}'::jsonb);
   IF v_run.step_index >= jsonb_array_length(coalesce(v_def->'steps','[]'::jsonb)) THEN
     UPDATE public.private_card_effect_runs_v1
       SET effect_index=effect_index+1, step_index=0, variables='{}'::jsonb, waiting=NULL, updated_at=now()
       WHERE room_id=p_room_id;
     CONTINUE;
   END IF;

   v_step:=v_def->'steps'->v_run.step_index;
   v_op:=v_step->>'op';
   v_vars:=coalesce(v_run.variables,'{}'::jsonb);
   v_owner:=coalesce(nullif(v_entry->>'__actor_user_id','')::uuid,v_run.actor_user_id);
   v_source_user:=coalesce(nullif(v_entry->>'__source_user_id','')::uuid,v_run.source_user_id);
   v_effect_id:=v_def->>'effectId';
   SELECT * INTO v_match FROM public.room_match_states WHERE room_id=p_room_id;

   IF v_step ? 'when' AND NOT public.private_card_effect_condition_matches_v1(
     p_room_id,v_owner,v_source_user,coalesce(v_effect_source_card,'{}'::jsonb),
     coalesce(v_effect_context,'{}'::jsonb),v_vars,v_step->'when'
   ) THEN
     UPDATE public.private_card_effect_runs_v1 SET step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
     CONTINUE;
   END IF;

   IF v_op='refill_deck_from_remove_area' THEN
     SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     IF jsonb_array_length(coalesce(v_game.deck_order,'[]'::jsonb)) < 4 AND coalesce((v_step->>'includeRemoveArea')::boolean,false) THEN
       v_deck:=coalesce(v_game.deck_order,'[]'::jsonb)||coalesce(v_game.remove_cards,'[]'::jsonb);
       SELECT coalesce(jsonb_agg(e.value ORDER BY random()),'[]'::jsonb) INTO v_data FROM jsonb_array_elements(v_deck) e(value);
       UPDATE public.room_player_game_states SET deck_order=v_data,remove_cards='[]'::jsonb,updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_owner;
       UPDATE public.room_player_turn_boards SET remove_count=0,updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_owner;
     END IF;

   ELSIF v_op='peek_top_cards' THEN
     SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     v_n:=least(greatest(0,coalesce((v_step->>'count')::integer,0)),jsonb_array_length(coalesce(v_game.deck_order,'[]'::jsonb)));
     SELECT coalesce(jsonb_agg(jsonb_build_object('instance_id',e.value->>'instance_id','owner_user_id',v_owner,'zone','peek','card',e.value) ORDER BY e.ordinality)
       FILTER(WHERE e.ordinality<=v_n),'[]'::jsonb)
       INTO v_data FROM jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality);
     SELECT coalesce(jsonb_agg(e.value ORDER BY e.ordinality) FILTER(WHERE e.ordinality>v_n),'[]'::jsonb)
       INTO v_deck FROM jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality);
     UPDATE public.room_player_game_states SET deck_order=v_deck,updated_at=now() WHERE room_id=p_room_id AND user_id=v_owner;
     UPDATE public.private_card_effect_runs_v1 SET variables=jsonb_set(variables,ARRAY[v_step->>'saveAs'],v_data,true),
       step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
     CONTINUE;

   ELSIF v_op='select_trait' THEN
     v_waiting:=jsonb_build_object(
       'kind','trait','save_as',coalesce(v_step->>'saveAs','selected_trait'),
       'chooser_user_id',v_owner
     );
     v_pending:=jsonb_build_object(
       'type','card_effect_trait_selection','effect_id',v_effect_id,
       'source_instance_id',v_effect_source_instance_id,'source_user_id',v_owner,
       'chooser_user_id',v_owner,
       'prompt',coalesce(v_step->>'prompt','조사할 특징을 하나 지정하세요.')
     );
     UPDATE public.private_card_effect_runs_v1
       SET waiting=v_waiting,updated_at=now() WHERE room_id=p_room_id;
     UPDATE public.room_match_states
       SET pending_action=v_pending||jsonb_build_object(
         'source_card',coalesce(v_effect_source_card,'{}'::jsonb),
         'source_card_name',coalesce(v_effect_source_card->>'name','')
       ),
       state_version=state_version+1,
       last_action_label='카드 효과: 조사할 특징을 지정해 주세요.'
       WHERE room_id=p_room_id;
     RETURN;

   ELSIF v_op='select_cards' THEN
     v_from:=v_step->>'from';
     v_min_select:=coalesce(nullif(v_step->>'min','')::integer,0);
     v_max_select:=coalesce(nullif(v_step->>'max','')::integer,1);
     IF nullif(v_step->>'minFrom','') IS NOT NULL THEN
       v_path:=string_to_array(replace(v_step->>'minFrom','vars.',''),'.');
       v_data:=v_vars #> v_path;
       v_min_select:=CASE WHEN jsonb_typeof(v_data)='number' THEN greatest(0,(v_data#>>'{}')::integer)
         WHEN jsonb_typeof(v_data)='object' THEN greatest(0,coalesce((v_data->>'count')::integer,0)) ELSE 0 END;
     END IF;
     IF nullif(v_step->>'maxFrom','') IS NOT NULL THEN
       v_path:=string_to_array(replace(v_step->>'maxFrom','vars.',''),'.');
       v_data:=v_vars #> v_path;
       v_max_select:=CASE WHEN jsonb_typeof(v_data)='number' THEN greatest(0,(v_data#>>'{}')::integer)
         WHEN jsonb_typeof(v_data)='object' THEN greatest(0,coalesce((v_data->>'count')::integer,0)) ELSE v_max_select END;
     END IF;
     v_options:=public.private_card_effect_get_candidates_v1(
       p_room_id,v_owner,v_source_user,v_from,coalesce(v_step->'filter','{}'::jsonb),
       coalesce(v_step->>'targetController','self'),v_step->>'uniqueBy',v_vars
     );
     v_selected_ids:='{}'::text[];
     IF jsonb_typeof(v_step->'excludeVariables')='array' THEN
       FOR v_selected IN SELECT value FROM jsonb_array_elements(v_step->'excludeVariables') LOOP
         v_path:=string_to_array(replace(coalesce(v_selected #>> '{}',''),'vars.',''),'.');
         v_current:=v_vars #> v_path;
         FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_current,'[]'::jsonb)) LOOP
           v_card:=coalesce(v_item->'card',v_item);
           v_selected_ids:=array_append(v_selected_ids,coalesce(v_card->>'instance_id',v_item->>'instance_id',''));
         END LOOP;
       END LOOP;
       SELECT coalesce(jsonb_agg(o.value ORDER BY o.ordinality),'[]'::jsonb)
         INTO v_options
       FROM jsonb_array_elements(coalesce(v_options,'[]'::jsonb)) WITH ORDINALITY o(value,ordinality)
       WHERE NOT (coalesce(o.value->>'instance_id',o.value#>>'{card,instance_id}','')=ANY(v_selected_ids));
     END IF;
     v_n:=jsonb_array_length(coalesce(v_options,'[]'::jsonb));
     IF v_n=0 AND v_min_select=0 THEN
       IF nullif(v_step->>'emptyMessage','') IS NOT NULL THEN
         INSERT INTO public.private_match_action_logs(room_id,turn_number,actor_user_id,action_label)
         SELECT p_room_id,coalesce(rms.turn_number,0),v_owner,v_step->>'emptyMessage'
         FROM public.room_match_states rms
         WHERE rms.room_id=p_room_id;
       END IF;
       UPDATE public.private_card_effect_runs_v1 SET variables=jsonb_set(variables,ARRAY[v_step->>'saveAs'],'[]'::jsonb,true),
         step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
       CONTINUE;
     END IF;
     IF v_n < v_min_select THEN
       RAISE EXCEPTION '효과 처리에 필요한 선택 대상이 부족합니다.';
     END IF;
     v_target_owner:=v_owner;
     IF coalesce(v_step->>'chooser','self')='opponent' THEN
       SELECT user_id INTO v_target_owner
       FROM public.room_players
       WHERE room_id=p_room_id AND user_id<>v_owner
       ORDER BY seat LIMIT 1;
       IF v_target_owner IS NULL THEN RAISE EXCEPTION '효과 대상을 선택할 상대 플레이어가 없습니다.'; END IF;
     END IF;
     v_waiting:=jsonb_build_object('kind','selection','save_as',v_step->>'saveAs','options',v_options,
       'min',v_min_select,'max',v_max_select,
       'chooser_user_id',v_target_owner,
       'unique_by',v_step->>'uniqueBy','prompt',coalesce(v_step->>'prompt','효과 대상을 선택하세요.'));
     IF nullif(v_step->>'displayVariable','') IS NOT NULL THEN
       v_path:=string_to_array(replace(v_step->>'displayVariable','vars.',''),'.');
       v_waiting:=v_waiting||jsonb_build_object('display_options',coalesce(v_vars #> v_path,'[]'::jsonb));
     END IF;
     v_pending:=jsonb_build_object('type','card_effect_selection','effect_id',v_effect_id,
       'source_instance_id',v_effect_source_instance_id,'chooser_user_id',v_target_owner,
       'prompt',coalesce(v_step->>'prompt','효과 대상을 선택하세요.'),
       'min',v_min_select,'max',v_max_select,
       'optional',coalesce((v_step->>'optional')::boolean,false));
     UPDATE public.private_card_effect_runs_v1 SET waiting=v_waiting,updated_at=now() WHERE room_id=p_room_id;
     UPDATE public.room_match_states SET pending_action=v_pending||jsonb_build_object('source_card',coalesce(v_effect_source_card,'{}'::jsonb),'source_card_name',coalesce(v_effect_source_card->>'name','')),state_version=state_version+1,
       last_action_label='카드 효과: 플레이어의 카드 선택을 기다립니다.' WHERE room_id=p_room_id;
     RETURN;

   ELSIF v_op='filter_cards' THEN
     -- Filter an existing variable without asking the player to select cards.
     -- Keep the same wrapped card shape used by select_cards so later
     -- conditions can inspect vars.<saveAs>.count and the matched cards.
     v_from:=coalesce(v_step->>'from','');
     v_options:=public.private_card_effect_get_candidates_v1(
       p_room_id,v_owner,v_source_user,v_from,coalesce(v_step->'filter','{}'::jsonb),
       coalesce(v_step->>'targetController','self'),v_step->>'uniqueBy',v_vars
     );
     v_vars:=jsonb_set(coalesce(v_vars,'{}'::jsonb),ARRAY[v_step->>'saveAs'],coalesce(v_options,'[]'::jsonb),true);
     UPDATE public.private_card_effect_runs_v1
       SET variables=v_vars,step_index=step_index+1,updated_at=now()
       WHERE room_id=p_room_id;
     CONTINUE;

   ELSIF v_op='calculate_switch_count' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'deploymentVariable',''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     SELECT count(*)::integer INTO v_required_switch
       FROM public.room_player_turn_boards b
       CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
       WHERE b.room_id=p_room_id AND b.user_id=v_owner
         AND public.private_card_effect_is_character_v1(e.value);
     v_required_switch:=greatest(0,v_required_switch+jsonb_array_length(coalesce(v_data,'[]'::jsonb))-5);
     v_vars:=jsonb_set(v_vars,ARRAY[v_step->>'saveAs'],to_jsonb(v_required_switch),true);
     UPDATE public.private_card_effect_runs_v1 SET variables=v_vars,step_index=step_index+1,updated_at=now()
       WHERE room_id=p_room_id;
     CONTINUE;

   ELSIF v_op='calculate_hand_difference' THEN
     SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     v_n:=jsonb_array_length(coalesce(v_game.hand,'[]'::jsonb));
     IF coalesce(v_step->>'mode','deficit')='excess' THEN
       v_n:=greatest(0,v_n-coalesce(nullif(v_step->>'targetCount','')::integer,0));
     ELSE
       v_n:=greatest(0,coalesce(nullif(v_step->>'targetCount','')::integer,0)-v_n);
     END IF;
     v_vars:=jsonb_set(coalesce(v_vars,'{}'::jsonb),ARRAY[v_step->>'saveAs'],to_jsonb(v_n),true);
     UPDATE public.private_card_effect_runs_v1
       SET variables=v_vars,step_index=step_index+1,updated_at=now()
       WHERE room_id=p_room_id;
     CONTINUE;

   ELSIF v_op='rest_cards' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item);
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       IF nullif(v_card->>'instance_id','') IS NOT NULL THEN
         PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',
           jsonb_build_object('rested',true,'status','rested'));
       END IF;
     END LOOP;

   ELSIF v_op='ready_cards' THEN
      v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
      v_data:=v_vars #> v_path;
      FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
        v_card:=coalesce(v_item->'card',v_item);
        v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
        v_current:=public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_card->>'instance_id');
        IF v_current IS NULL THEN CONTINUE; END IF;
        v_is_stunned:=lower(coalesce(v_current->>'status','')) IN ('stunned','stun','스턴');
        IF v_is_stunned THEN
          PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',
            jsonb_build_object('rested',true,'status','stunned'));
        ELSE
          PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',
            jsonb_build_object('rested',false,'status','active'));
        END IF;
      END LOOP;
    ELSIF v_op='stun_cards' THEN
      v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
      v_data:=v_vars #> v_path;
      FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
        v_card:=coalesce(v_item->'card',v_item);
        v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
        IF public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_card->>'instance_id') IS NOT NULL THEN
          PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',
            jsonb_build_object('rested',false,'status','stunned'));
        END IF;
      END LOOP;
    ELSIF v_op='stun_action_character' THEN
      v_target_owner:=nullif(v_effect_context->>'action_character_user_id','')::uuid;
      v_contact_instance:=coalesce(nullif(v_effect_context->>'action_character_instance_id',''),
        nullif(v_effect_context->>'attacker_instance_id',''));
      IF v_target_owner IS NOT NULL AND v_contact_instance IS NOT NULL THEN
        SELECT e.value INTO v_card
        FROM public.room_player_turn_boards b
        CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
        WHERE b.room_id=p_room_id AND b.user_id=v_target_owner
          AND e.value->>'instance_id'=v_contact_instance LIMIT 1;
        IF v_card IS NOT NULL AND public.private_card_effect_is_character_v1(v_card)
          AND lower(coalesce(v_card->>'status','')) NOT IN ('stunned','stun','스턴') THEN
          PERFORM public.private_card_effect_patch_card_v1(
            p_room_id,v_target_owner,v_contact_instance,jsonb_build_object('rested',false,'status','stunned')
          );
        END IF;
      END IF;

    ELSIF v_op='return_unselected_to_deck_top' THEN
      v_from:=coalesce(v_step->>'from','');
      v_path:=string_to_array(replace(v_from,'vars.',''),'.');
      v_data:=v_vars #> v_path;
      v_selected_ids:='{}'::text[];
      v_remaining:='[]'::jsonb;
      IF nullif(v_step->>'selectedVariable','') IS NOT NULL THEN
        v_path:=string_to_array(replace(v_step->>'selectedVariable','vars.',''),'.');
        v_current:=v_vars #> v_path;
        FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_current,'[]'::jsonb)) LOOP
          v_card:=coalesce(v_item->'card',v_item);
          v_selected_ids:=array_append(v_selected_ids,coalesce(v_card->>'instance_id',v_item->>'instance_id',''));
        END LOOP;
      END IF;
      FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
        v_card:=coalesce(v_item->'card',v_item);
        IF NOT (coalesce(v_card->>'instance_id',v_item->>'instance_id','')=ANY(v_selected_ids)) THEN
          v_remaining:=v_remaining||jsonb_build_array(v_item);
        END IF;
      END LOOP;
      IF jsonb_array_length(coalesce(v_remaining,'[]'::jsonb))>0 THEN
        v_target_owner:=coalesce(nullif(v_remaining->0->>'owner_user_id','')::uuid,v_owner);
        SELECT coalesce(jsonb_agg(coalesce(e.value->'card',e.value) ORDER BY e.ordinality),'[]'::jsonb)
          INTO v_ordered
        FROM jsonb_array_elements(v_remaining) WITH ORDINALITY e(value,ordinality);
        UPDATE public.room_player_game_states
          SET deck_order=coalesce(v_ordered,'[]'::jsonb)||coalesce(deck_order,'[]'::jsonb),updated_at=now()
        WHERE room_id=p_room_id AND user_id=v_target_owner;
      END IF;
      UPDATE public.private_card_effect_runs_v1
        SET step_index=step_index+1,updated_at=now()
      WHERE room_id=p_room_id;
      CONTINUE;

    ELSIF v_op='disable_original_abilities' THEN
      v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
      v_data:=v_vars #> v_path;
      FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
        v_card:=coalesce(v_item->'card',v_item);
        v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
        IF public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_card->>'instance_id') IS NOT NULL THEN
          PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',
            jsonb_build_object('dsl_original_abilities_disabled',true,
              'dsl_original_abilities_disabled_until_turn',v_match.turn_number));
        END IF;
      END LOOP;
    ELSIF v_op='ready_source_character' THEN
     v_current:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
     IF v_current IS NOT NULL THEN
       PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_source_user,v_effect_source_instance_id,
         jsonb_build_object('rested',false,'status','active'));
     END IF;


   ELSIF v_op='grant_contact_remove' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
     v_data:=v_vars #> v_path; v_item:=v_data->0; v_card:=coalesce(v_item->'card',v_item);
     IF v_item IS NOT NULL AND nullif(v_card->>'instance_id','') IS NOT NULL THEN
       v_current:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
       IF v_current IS NULL THEN RAISE EXCEPTION '컨택 리무브 효과를 부여할 원본 캐릭터를 찾지 못했습니다.'; END IF;
       PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_source_user,v_effect_source_instance_id,
         jsonb_build_object('dsl_contact_watch_target_instance_id',v_card->>'instance_id',
           'dsl_contact_watch_expires_turn',v_match.turn_number));
     END IF;

   ELSIF v_op='modify_contact_target_level' THEN
     v_contact_user:=nullif(v_effect_context#>>'{contact,target_user_id}','')::uuid;
     v_contact_instance:=coalesce(v_effect_context#>>'{contact,target_instance_id}',v_effect_context#>>'{contact,target_id}');
     v_current:=CASE WHEN v_contact_user IS NOT NULL AND v_contact_instance IS NOT NULL
       THEN public.private_card_effect_get_card_v1(p_room_id,v_contact_user,v_contact_instance) ELSE NULL END;
     IF v_current IS NOT NULL THEN
       v_amount:=coalesce(nullif(v_step->>'amount','')::integer,-1);
       PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_contact_user,v_contact_instance,
         jsonb_build_object('level_bonus',coalesce(nullif(v_current->>'level_bonus','')::numeric,0)+v_amount,
           'dsl_temporary_level_bonus',coalesce(nullif(v_current->>'dsl_temporary_level_bonus','')::numeric,0)+v_amount));
     END IF;

   ELSIF v_op='remove_all_contacting_characters' THEN
     v_contact_attacker_user:=nullif(v_effect_context#>>'{contact,attacker_user_id}','')::uuid;
     v_contact_attacker_instance:=coalesce(v_effect_context#>>'{contact,attacker_instance_id}',v_effect_context#>>'{contact,attacker_id}');
     v_contact_user:=nullif(v_effect_context#>>'{contact,target_user_id}','')::uuid;
     v_contact_instance:=coalesce(v_effect_context#>>'{contact,target_instance_id}',v_effect_context#>>'{contact,target_id}');
     v_current:=CASE WHEN v_contact_attacker_user IS NOT NULL AND v_contact_attacker_instance IS NOT NULL
       THEN public.private_card_effect_get_card_v1(p_room_id,v_contact_attacker_user,v_contact_attacker_instance) ELSE NULL END;
     IF v_current IS NOT NULL THEN
       PERFORM public.private_card_effect_move_card_v1(p_room_id,v_contact_attacker_user,'field',v_current,'remove_area',v_contact_attacker_user);
     END IF;
     v_current:=CASE WHEN v_contact_user IS NOT NULL AND v_contact_instance IS NOT NULL
       THEN public.private_card_effect_get_card_v1(p_room_id,v_contact_user,v_contact_instance) ELSE NULL END;
     IF v_current IS NOT NULL THEN
       PERFORM public.private_card_effect_move_card_v1(p_room_id,v_contact_user,'field',v_current,'remove_area',v_contact_user);
     END IF;
     UPDATE public.room_match_states SET pending_action=NULL,state_version=state_version+1,
       last_action_label='카드 효과: 컨택 중인 모든 캐릭터가 리무브되어 컨택이 종료되었습니다.'
     WHERE room_id=p_room_id AND pending_action->>'type'='character_contact';

   ELSIF v_op='modify_contact_ap' THEN

     SELECT pending_action INTO v_pending
       FROM public.room_match_states WHERE room_id=p_room_id FOR UPDATE;
     IF coalesce(v_pending->>'type','')<>'character_contact' THEN
       RAISE EXCEPTION '컨택 AP를 변경할 진행 중인 컨택이 없습니다.';
     END IF;
     v_amount:=coalesce(nullif(v_step->>'amount','')::integer,0);
     IF v_pending->>'attacker_user_id'=v_source_user::text THEN
       v_pending:=jsonb_set(v_pending,'{attacker_bonus}',
         to_jsonb(coalesce((v_pending->>'attacker_bonus')::integer,0)+v_amount),true);
     ELSIF v_pending->>'target_user_id'=v_source_user::text THEN
       v_pending:=jsonb_set(v_pending,'{target_bonus}',
         to_jsonb(coalesce((v_pending->>'target_bonus')::integer,0)+v_amount),true);
     ELSE
       RAISE EXCEPTION '컨택 참가자와 효과 발동 카드의 소유자가 일치하지 않습니다.';
     END IF;
     UPDATE public.room_match_states SET pending_action=v_pending||jsonb_build_object('source_card',coalesce(v_effect_source_card,'{}'::jsonb),'source_card_name',coalesce(v_effect_source_card->>'name','')),state_version=state_version+1,
       last_action_label='카드 효과: 컨택 AP가 변경되었습니다.' WHERE room_id=p_room_id;

   ELSIF v_op='flip_evidence' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'from',''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     v_selected_ids:='{}'::text[];
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item);
       IF nullif(v_card->>'instance_id','') IS NOT NULL THEN
         v_selected_ids:=array_append(v_selected_ids,v_card->>'instance_id');
       END IF;
     END LOOP;
     UPDATE public.room_player_game_states g
       SET evidence_cards=coalesce((
         SELECT jsonb_agg(CASE WHEN e.value->>'instance_id'=ANY(v_selected_ids)
           THEN e.value||jsonb_build_object('face_up',true) ELSE e.value END ORDER BY e.ordinality)
         FROM jsonb_array_elements(coalesce(g.evidence_cards,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)
       ),'[]'::jsonb),updated_at=now()
       WHERE g.room_id=p_room_id AND g.user_id=v_owner;

   ELSIF v_op='attach_top_card' THEN
     -- Attach the top deck card to the host selected in the target variable.
     -- set_cards is the same field used by the existing manual SET action.
     v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_contact_instance:=coalesce(v_item->>'instance_id',v_item#>>'{card,instance_id}');
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       IF v_contact_instance IS NULL THEN RAISE EXCEPTION '세트할 현장 캐릭터의 식별 정보가 없습니다.'; END IF;

       SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
       v_card:=coalesce(v_game.deck_order->0,'{}'::jsonb);
       IF v_card ? 'instance_id' THEN
         v_current:=public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_contact_instance);
         IF v_current IS NULL THEN RAISE EXCEPTION '덱 카드를 세트할 대상 캐릭터가 현장에 없습니다.'; END IF;
         UPDATE public.room_player_game_states
         SET deck_order=public.private_card_effect_remove_from_array_v1(deck_order,v_card->>'instance_id'),updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_owner;
         v_patch:=jsonb_build_object(
           'set_cards',coalesce(v_current->'set_cards','[]'::jsonb)||jsonb_build_array(
             (v_card-'rested'-'status'-'ap_bonus'-'level_bonus'-'summoned_this_turn'-'resolving')
             ||jsonb_build_object('face_up',coalesce((v_step->>'faceUp')::boolean,false),
               'set_owner_user_id',v_owner,'host_instance_id',v_contact_instance)
           )
         );
         PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_contact_instance,v_patch);
       END IF;
     END LOOP;

   ELSIF v_op='win_game' THEN
     UPDATE public.room_match_states
       SET game_over=true,winner_user_id=v_owner,winner_turn_number=turn_number,
           pending_action=NULL,state_version=state_version+1,
           last_action_label='카드 효과로 게임에서 승리했습니다.'
       WHERE room_id=p_room_id AND game_over IS NOT TRUE;

   ELSIF v_op='reveal_opponent_hand' THEN
     SELECT user_id INTO v_target_owner FROM public.room_players
       WHERE room_id=p_room_id AND user_id<>v_owner ORDER BY seat LIMIT 1;
     SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id=v_target_owner FOR UPDATE;
     SELECT coalesce(jsonb_agg(e.value ORDER BY e.ordinality),'[]'::jsonb)
       INTO v_selected
       FROM jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality);
     v_waiting:=jsonb_build_object('kind','ack','advance_step',true,'chooser_user_id',v_target_owner);
     v_pending:=jsonb_build_object('type','card_effect_reveal_ack','effect_id',v_effect_id,
       'source_instance_id',v_effect_source_instance_id,'chooser_user_id',v_target_owner,
       'source_user_id',v_owner,'prompt',coalesce(v_step->>'prompt','상대 손패 공개를 확인해 주세요.'),
       'revealed_cards',v_selected);
     UPDATE public.private_card_effect_runs_v1 SET waiting=v_waiting,updated_at=now() WHERE room_id=p_room_id;
     UPDATE public.room_match_states SET pending_action=v_pending||jsonb_build_object('source_card',coalesce(v_effect_source_card,'{}'::jsonb),'source_card_name',coalesce(v_effect_source_card->>'name','')),state_version=state_version+1,
       last_action_label='카드 효과: 상대 손패 공개 확인을 기다립니다.' WHERE room_id=p_room_id;
     RETURN;

   ELSIF v_op='investigate_opponent_deck' THEN
     SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id<>v_owner ORDER BY seat LIMIT 1 FOR UPDATE;
     v_n:=least(greatest(0,coalesce(nullif(v_step->>'count','')::integer,1)),
       jsonb_array_length(coalesce(v_game.deck_order,'[]'::jsonb)));
     IF v_n>1 THEN
       SELECT coalesce(jsonb_agg(jsonb_build_object(
         'instance_id',e.value->>'instance_id','owner_user_id',v_game.user_id,
         'zone','opponent_deck','card',e.value
       ) ORDER BY e.ordinality),'[]'::jsonb)
       INTO v_selected
       FROM jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb))
         WITH ORDINALITY e(value,ordinality)
       WHERE e.ordinality<=v_n;
       SELECT coalesce(jsonb_agg(e.value ORDER BY e.ordinality)
         FILTER(WHERE e.ordinality>v_n),'[]'::jsonb)
       INTO v_deck
       FROM jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb))
         WITH ORDINALITY e(value,ordinality);
       UPDATE public.room_player_game_states
         SET deck_order=v_deck,updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_game.user_id;

       v_waiting:=jsonb_build_object(
         'kind','order','options',v_selected,
         'save_as','__opponent_deck_inspection_order',
         'result_save_as',coalesce(v_step->>'saveAs','investigated'),
         'trait_variable',coalesce(v_step->>'traitVariable','selected_trait'),
         'destination',coalesce(v_step->>'destination','deck_bottom'),
         'chooser_user_id',v_game.user_id,
         'prompt',coalesce(v_step->>'prompt','공개한 카드를 원하는 순서로 덱 아래에 놓으세요.')
       );
       v_pending:=jsonb_build_object(
         'type','card_effect_order','effect_id',v_effect_id,
         'source_instance_id',v_effect_source_instance_id,
         'source_user_id',v_owner,'chooser_user_id',v_game.user_id,
         'prompt',coalesce(v_step->>'prompt','공개한 카드를 원하는 순서로 덱 아래에 놓으세요.'),
         'options_count',jsonb_array_length(v_selected),
         'revealed_cards',v_selected
       );
       UPDATE public.private_card_effect_runs_v1
         SET variables=v_vars,waiting=v_waiting,updated_at=now()
         WHERE room_id=p_room_id;
       UPDATE public.room_match_states
         SET pending_action=v_pending||jsonb_build_object(
           'source_card',coalesce(v_effect_source_card,'{}'::jsonb),
           'source_card_name',coalesce(v_effect_source_card->>'name','')
         ),
         state_version=state_version+1,
         last_action_label='카드 효과: 상대 덱 위 카드 공개 및 순서 지정을 기다립니다.'
         WHERE room_id=p_room_id;
       RETURN;
     END IF;
     v_card:=coalesce(v_game.deck_order->0,'{}'::jsonb);
     IF v_card ? 'instance_id' THEN
       UPDATE public.room_player_game_states
         SET deck_order=public.private_card_effect_remove_from_array_v1(deck_order,v_card->>'instance_id')||jsonb_build_array(v_card),
             updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_game.user_id;
       v_selected:=jsonb_build_array(v_card);
       v_vars:=jsonb_set(coalesce(v_vars,'{}'::jsonb),ARRAY[v_step->>'saveAs'],
         jsonb_build_object('revealed',v_selected,'card',v_card,
           'has_level_at_most_7',coalesce(nullif(v_card->>'cost','')::integer,nullif(v_card->>'level','')::integer,999)<=7),true);
       v_waiting:=jsonb_build_object('kind','ack','advance_step',true,'chooser_user_id',v_game.user_id);
       v_pending:=jsonb_build_object('type','card_effect_reveal_ack','effect_id',v_effect_id,
         'source_instance_id',v_effect_source_instance_id,'chooser_user_id',v_game.user_id,
         'source_user_id',v_owner,'prompt',coalesce(v_step->>'prompt','상대 덱 위 카드를 공개하고 확인해 주세요.'),
         'revealed_cards',v_selected);
       UPDATE public.private_card_effect_runs_v1 SET variables=v_vars,waiting=v_waiting,updated_at=now() WHERE room_id=p_room_id;
       UPDATE public.room_match_states SET pending_action=v_pending||jsonb_build_object('source_card',coalesce(v_effect_source_card,'{}'::jsonb),'source_card_name',coalesce(v_effect_source_card->>'name','')),state_version=state_version+1,
         last_action_label='카드 효과: 상대 덱 위 카드 공개 확인을 기다립니다.' WHERE room_id=p_room_id;
       RETURN;
     ELSE
       v_vars:=jsonb_set(coalesce(v_vars,'{}'::jsonb),ARRAY[v_step->>'saveAs'],
         jsonb_build_object('revealed','[]'::jsonb,'has_level_at_most_7',false),true);
       UPDATE public.private_card_effect_runs_v1 SET variables=v_vars,step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
       CONTINUE;
     END IF;

   ELSIF v_op='grant_bond_alias' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     v_name:=coalesce(v_step->>'name','*');
     SELECT turn_number INTO v_turn FROM public.room_match_states WHERE room_id=p_room_id;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item);
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       IF nullif(v_card->>'instance_id','') IS NOT NULL THEN
         v_current:=public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_card->>'instance_id');
         v_selected:=coalesce(v_current->'dsl_bond_name_overrides','[]'::jsonb);
         v_selected:=v_selected||jsonb_build_array(jsonb_build_object(
           'name',v_name,'anyName',v_name='*','expires_turn_number',v_turn
         ));
         PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',
           jsonb_build_object('dsl_bond_name_overrides',v_selected));
       END IF;
     END LOOP;

   ELSIF v_op='schedule_move_to_deck_bottom' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     SELECT turn_number INTO v_turn FROM public.room_match_states WHERE room_id=p_room_id;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item);
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       IF nullif(v_card->>'instance_id','') IS NOT NULL THEN
         PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',
           jsonb_build_object('dsl_return_to_deck_bottom_turn',v_turn,
             'dsl_return_to_deck_bottom_after_user_id',v_owner));
       END IF;
     END LOOP;

   ELSIF v_op='set_turn_flag' THEN
     SELECT turn_number INTO v_turn FROM public.room_match_states WHERE room_id=p_room_id;
     UPDATE public.room_player_turn_boards
       SET case_effect_uses=jsonb_set(coalesce(case_effect_uses,'{}'::jsonb),
         ARRAY[coalesce(v_step->>'key','')],to_jsonb(v_turn::text),true),
         updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_owner;

   ELSIF v_op='start_contact' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     v_item:=v_data->0;
     v_card:=coalesce(v_item->'card',v_item);
     v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,NULL);
     IF v_target_owner IS NULL OR v_target_owner=v_owner OR v_card IS NULL OR v_card->>'instance_id' IS NULL THEN
       RAISE EXCEPTION '컨택할 상대 캐릭터를 찾지 못했습니다.';
     END IF;
     v_current:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
     IF v_current IS NULL THEN RAISE EXCEPTION '컨택을 시작할 현장 캐릭터를 찾지 못했습니다.'; END IF;
     -- The ability already paid its sleep cost. Temporarily satisfy the normal
     -- declare-contact validation; the action immediately rests the attacker again.
     IF coalesce((v_current->>'rested')::boolean,false) OR coalesce(v_current->>'status','active')='rested' THEN
       PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_source_user,v_effect_source_instance_id,
         jsonb_build_object('rested',false,'status','active'));
     END IF;
     -- A human may acknowledge the AI's target reveal. Continue the contact as
     -- the ability controller (v_owner), not as the acknowledging player.
     PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
     PERFORM set_config('request.jwt.claims',jsonb_build_object(
       'sub',v_owner::text,'role','authenticated'
     )::text,true);
     PERFORM public.perform_private_turn_action_v2(p_room_id,'declare_contact',jsonb_build_object(
       'attacker_instance_id',v_effect_source_instance_id,
       'target_instance_id',v_card->>'instance_id',
       'target_user_id',v_target_owner,
       'allow_newly_played',false,
       'allow_active_target',false
     ));
     PERFORM set_config('request.jwt.claim.sub',coalesce(v_old_sub,''),true);
     PERFORM set_config('request.jwt.claims',coalesce(v_old_claims,''),true);

   ELSIF v_op='reveal_cards' THEN
      v_path:=string_to_array(replace(coalesce(v_step->>'from',''), 'vars.',''),'.');
      v_data:=v_vars #> v_path;
      SELECT coalesce(jsonb_agg(coalesce(e.value->'card',e.value) ORDER BY e.ordinality),'[]'::jsonb)
        INTO v_selected FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality);
      IF jsonb_array_length(coalesce(v_selected,'[]'::jsonb))=0 THEN
        UPDATE public.private_card_effect_runs_v1 SET step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
        CONTINUE;
      END IF;
      IF coalesce((v_step->>'awaitAcknowledgement')::boolean,false) IS NOT TRUE THEN
        UPDATE public.room_match_states SET state_version=state_version+1,
          last_action_label='카드 효과: 선택한 카드를 공개했습니다.' WHERE room_id=p_room_id;
        UPDATE public.private_card_effect_runs_v1 SET step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
        CONTINUE;
      END IF;
      IF coalesce((v_step->>'requireBothAcknowledgements')::boolean,false) THEN
        SELECT coalesce(jsonb_agg(to_jsonb(rp.user_id::text) ORDER BY rp.seat),'[]'::jsonb)
          INTO v_ack_required
          FROM public.room_players rp WHERE rp.room_id=p_room_id;
        IF jsonb_array_length(v_ack_required)<2 THEN
          RAISE EXCEPTION '양측 공개 확인에는 방 참가자 2명이 필요합니다.';
        END IF;
        SELECT ai_user_id INTO v_ai_user_id
          FROM public.private_ai_battles WHERE room_id=p_room_id;
        -- The AI owner has already examined the cards as part of its own effect
        -- resolution, so count that side as acknowledged before asking the human.
        v_ack_ids:=CASE WHEN v_ai_user_id IS NOT NULL AND v_ai_user_id=v_owner
          THEN jsonb_build_array(v_ai_user_id::text) ELSE '[]'::jsonb END;
        SELECT candidate.value::uuid INTO v_ack_user
          FROM jsonb_array_elements_text(v_ack_required) candidate(value)
          WHERE NOT (v_ack_ids @> jsonb_build_array(candidate.value))
          LIMIT 1;
        IF v_ack_user IS NULL THEN
          UPDATE public.private_card_effect_runs_v1 SET step_index=step_index+1,updated_at=now()
            WHERE room_id=p_room_id;
          CONTINUE;
        END IF;
        v_waiting:=jsonb_build_object(
          'kind','ack','advance_step',true,'require_both_acknowledgements',true,
          'required_user_ids',v_ack_required,'acknowledged_user_ids',v_ack_ids,
          'chooser_user_id',v_ack_user
        );
        v_pending:=jsonb_build_object(
          'type','card_effect_reveal_ack','effect_id',v_effect_id,
          'source_instance_id',v_effect_source_instance_id,'chooser_user_id',v_ack_user,
          'source_user_id',v_owner,
          'prompt',coalesce(v_step->>'prompt','공개된 카드를 양쪽 플레이어가 확인해 주세요.'),
          'revealed_cards',v_selected,
          'require_both_acknowledgements',true,
          'required_user_ids',v_ack_required,'acknowledged_user_ids',v_ack_ids
        );
        UPDATE public.private_card_effect_runs_v1 SET waiting=v_waiting,updated_at=now()
          WHERE room_id=p_room_id;
        UPDATE public.room_match_states
          SET pending_action=v_pending||jsonb_build_object(
            'source_card',coalesce(v_effect_source_card,'{}'::jsonb),
            'source_card_name',coalesce(v_effect_source_card->>'name','')
          ),state_version=state_version+1,
          last_action_label='카드 효과: 공개된 카드의 양측 확인을 기다립니다.'
          WHERE room_id=p_room_id;
        RETURN;
      END IF;
      v_target_owner:=v_owner;
      IF coalesce(v_step->'to','[]'::jsonb) @> '["opponent"]'::jsonb THEN
        SELECT user_id INTO v_target_owner FROM public.room_players WHERE room_id=p_room_id AND user_id<>v_owner LIMIT 1;
      END IF;
      v_waiting:=jsonb_build_object('kind','ack','advance_step',true,'chooser_user_id',v_target_owner);
      v_pending:=jsonb_build_object('type','card_effect_reveal_ack','effect_id',v_effect_id,'source_instance_id',v_effect_source_instance_id,
        'chooser_user_id',v_target_owner,'source_user_id',v_owner,'prompt',CASE WHEN v_target_owner<>v_owner THEN '공개된 카드를 확인한 뒤 확인 완료를 눌러 주세요.' ELSE '카드 공개를 확인하고 효과를 계속 진행하세요.' END,
        'revealed_cards',v_selected);
      UPDATE public.private_card_effect_runs_v1 SET waiting=v_waiting,updated_at=now() WHERE room_id=p_room_id;
      UPDATE public.room_match_states SET pending_action=v_pending||jsonb_build_object('source_card',coalesce(v_effect_source_card,'{}'::jsonb),'source_card_name',coalesce(v_effect_source_card->>'name','')),state_version=state_version+1,
        last_action_label='카드 효과: 카드 공개 확인을 기다립니다.' WHERE room_id=p_room_id;
      RETURN;

    ELSIF v_op='move_cards' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'from',''), 'vars.',''),'.');
     v_data:=v_vars #> v_path;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item);
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       v_to:=coalesce(v_step->>'to','');
       IF v_to='field' AND nullif(v_step->>'entryMethod','') IS NOT NULL THEN
         v_card:=v_card||jsonb_build_object('entry_method',v_step->>'entryMethod');
       END IF;
       IF v_to='field' AND coalesce((v_step->>'rested')::boolean,false) THEN
         v_card:=v_card||jsonb_build_object('rested',true,'status','rested');
       END IF;
       IF v_to='evidence_area' AND v_step ? 'faceUp' THEN
         v_card:=v_card||jsonb_build_object('face_up',coalesce(nullif(v_step->>'faceUp','')::boolean,false));
       END IF;
       PERFORM public.private_card_effect_move_card_v1(p_room_id,v_target_owner,coalesce(v_item->>'zone','variable'),v_card,v_to,
         CASE WHEN v_to='hand' THEN v_target_owner ELSE v_target_owner END);
       IF v_to='field' THEN
         PERFORM public.private_card_effect_queue_field_entry_triggers_v1(p_room_id,v_target_owner,v_card);
         IF v_effect_id='card-0721-solution-remove-all-and-deploy-black' THEN
           UPDATE public.room_match_states
             SET state_version=state_version+1,
                 last_action_label=format(
                   '깡 효과: %s 캐릭터를 현장에 등장시켰습니다.',
                   coalesce(v_card->>'name',v_card->>'key','선택한')
                 )
           WHERE room_id=p_room_id;
         END IF;
       END IF;
     END LOOP;

   ELSIF v_op='move_selected_to_deck_bottom' THEN
     -- Collect every explicitly selected card from the configured variables.
     -- ID0735 selects one opponent field character and, optionally, one
     -- same-named opponent remove-area character; both must be moved together.
     v_ordered:=v_vars->'__ordered_selected';
     IF v_ordered IS NULL THEN
       v_remaining:='[]'::jsonb;
       FOR v_selected IN
         SELECT value FROM jsonb_array_elements(coalesce(v_step->'selectedVariables','[]'::jsonb))
       LOOP
         v_path:=string_to_array(replace(coalesce(v_selected #>> '{}',''),'vars.',''),'.');
         v_current:=v_vars #> v_path;
         FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_current,'[]'::jsonb)) LOOP
           v_card:=coalesce(v_item->'card',v_item);
           IF NOT EXISTS (
             SELECT 1
             FROM jsonb_array_elements(coalesce(v_remaining,'[]'::jsonb)) existing(value)
             WHERE coalesce(existing.value->>'instance_id',existing.value#>>'{card,instance_id}','')
               = coalesce(v_card->>'instance_id',v_item->>'instance_id','')
           ) THEN
             v_remaining:=v_remaining||jsonb_build_array(v_item);
           END IF;
         END LOOP;
       END LOOP;

       IF jsonb_array_length(coalesce(v_remaining,'[]'::jsonb))=0 THEN
         UPDATE public.private_card_effect_runs_v1
           SET step_index=step_index+1,updated_at=now()
           WHERE room_id=p_room_id;
         CONTINUE;
       END IF;

       IF coalesce(v_step->>'order','preserve')='player_choice'
          AND jsonb_array_length(v_remaining)>1 THEN
         v_target_owner:=v_owner;
         IF coalesce(v_step->>'chooser','self')='opponent' THEN
           SELECT user_id INTO v_target_owner
           FROM public.room_players
           WHERE room_id=p_room_id AND user_id<>v_owner
           ORDER BY seat LIMIT 1;
         END IF;
         v_waiting:=jsonb_build_object(
           'kind','order',
           'options',v_remaining,
           'save_as','__ordered_selected',
           'chooser_user_id',v_target_owner,
           'prompt',coalesce(v_step->>'orderPrompt','덱 아래로 보낼 카드의 순서를 정하세요.')
         );
         v_pending:=jsonb_build_object(
           'type','card_effect_order',
           'effect_id',v_effect_id,
           'chooser_user_id',v_target_owner,
           'prompt',coalesce(v_step->>'orderPrompt','덱 아래 카드의 순서를 정하세요.'),
           'options_count',jsonb_array_length(v_remaining)
         );
         UPDATE public.private_card_effect_runs_v1
           SET waiting=v_waiting,updated_at=now()
           WHERE room_id=p_room_id;
         UPDATE public.room_match_states
           SET pending_action=v_pending||jsonb_build_object(
                 'source_card',coalesce(v_effect_source_card,'{}'::jsonb),
                 'source_card_name',coalesce(v_effect_source_card->>'name','')
               ),
               state_version=state_version+1,
               last_action_label='카드 효과: 상대가 덱 아래 카드 순서를 정하기를 기다립니다.'
           WHERE room_id=p_room_id;
         RETURN;
       END IF;
       v_ordered:=v_remaining;
     END IF;

     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_ordered,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item);
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       PERFORM public.private_card_effect_move_card_v1(
         p_room_id,v_target_owner,coalesce(v_item->>'zone','variable'),
         v_card,'deck_bottom',v_target_owner
       );
     END LOOP;
     v_vars:=v_vars-'__ordered_selected';
     UPDATE public.private_card_effect_runs_v1
       SET variables=v_vars,step_index=step_index+1,updated_at=now()
       WHERE room_id=p_room_id;
     CONTINUE;

   ELSIF v_op IN ('move_unselected_to_deck_bottom','move_unselected_to_zone') THEN
     v_from:=v_step->>'from';
     v_path:=string_to_array(replace(coalesce(v_from,''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     v_selected_ids:='{}'::text[];
     -- Exclude every card already moved to a selected destination.
     -- Keep selectedVariable compatibility for existing definitions.
     FOR v_selected IN
       SELECT value FROM jsonb_array_elements(
         CASE WHEN jsonb_typeof(v_step->'selectedVariables')='array' THEN v_step->'selectedVariables'
              WHEN nullif(v_step->>'selectedVariable','') IS NOT NULL THEN jsonb_build_array(to_jsonb(v_step->>'selectedVariable'))
              ELSE '[]'::jsonb END
       )
     LOOP
       v_path:=string_to_array(replace(coalesce(v_selected #>> '{}',''),'vars.',''),'.');
       v_current:=v_vars #> v_path;
       FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_current,'[]'::jsonb)) LOOP
         v_card:=coalesce(v_item->'card',v_item);
         v_selected_ids:=array_append(v_selected_ids,coalesce(v_card->>'instance_id',v_item->>'instance_id',''));
       END LOOP;
     END LOOP;
     v_remaining:='[]'::jsonb;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item);
       IF NOT (coalesce(v_card->>'instance_id',v_item->>'instance_id','')=ANY(v_selected_ids)) THEN
         v_remaining:=v_remaining||jsonb_build_array(v_item);
       END IF;
     END LOOP;
     v_to:=CASE WHEN v_op='move_unselected_to_deck_bottom' THEN 'deck_bottom' ELSE v_step->>'to' END;
     IF coalesce(v_step->>'order','preserve')='player_choice' THEN
       v_ordered:=v_vars->'__ordered_unselected';
       IF v_ordered IS NULL THEN
         IF jsonb_array_length(coalesce(v_remaining,'[]'::jsonb))=0 THEN
           UPDATE public.private_card_effect_runs_v1 SET step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
           CONTINUE;
         ELSIF jsonb_array_length(coalesce(v_remaining,'[]'::jsonb))=1 THEN
           -- One card has no meaningful order choice; send it directly to the bottom.
           v_ordered:=v_remaining;
         ELSE
           v_waiting:=jsonb_build_object('kind','order','options',v_remaining,'save_as','__ordered_unselected',
             'chooser_user_id',v_owner,'prompt','덱 아래로 보낼 카드의 순서를 정하세요. (위에서부터 차례대로 선택)');
           v_pending:=jsonb_build_object('type','card_effect_order','effect_id',v_effect_id,'chooser_user_id',v_owner,
             'prompt','덱 아래 카드의 순서를 정하세요.','options_count',jsonb_array_length(v_remaining));
           UPDATE public.private_card_effect_runs_v1 SET waiting=v_waiting,updated_at=now() WHERE room_id=p_room_id;
           UPDATE public.room_match_states SET pending_action=v_pending||jsonb_build_object('source_card',coalesce(v_effect_source_card,'{}'::jsonb),'source_card_name',coalesce(v_effect_source_card->>'name','')),state_version=state_version+1,
             last_action_label='카드 효과: 덱 아래 카드 순서를 기다립니다.' WHERE room_id=p_room_id;
           RETURN;
         END IF;
       END IF;
       v_remaining:=coalesce(v_ordered,v_remaining);
     END IF;
     IF coalesce(v_step->>'order','preserve')='shuffle' THEN
       SELECT coalesce(jsonb_agg(e.value ORDER BY random()),'[]'::jsonb)
         INTO v_remaining
       FROM jsonb_array_elements(coalesce(v_remaining,'[]'::jsonb)) e(value);
     END IF;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_remaining,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item);
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       PERFORM public.private_card_effect_move_card_v1(p_room_id,v_target_owner,coalesce(v_item->>'zone','variable'),v_card,v_to,v_target_owner);
     END LOOP;
     IF v_step ? 'selectedVariable' AND v_vars ? '__ordered_unselected' THEN
       v_vars:=v_vars-'__ordered_unselected';
       UPDATE public.private_card_effect_runs_v1 SET variables=v_vars,step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
       CONTINUE;
     END IF;

   ELSIF v_op='reveal_until_match' THEN
     SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     v_data:=coalesce(v_game.deck_order,'[]'::jsonb); v_remaining:='[]'::jsonb; v_examined:=0; v_matched:=false; v_selected:='[]'::jsonb;
     FOR v_item IN SELECT value FROM jsonb_array_elements(v_data) WITH ORDINALITY e(value,ordinality) ORDER BY ordinality LOOP
       v_examined:=v_examined+1; v_card:=v_item;
       v_wrapper:=jsonb_build_object('instance_id',v_card->>'instance_id','owner_user_id',v_owner,'zone','peek','card',v_card);
       v_selected:=v_selected||jsonb_build_array(v_wrapper);
       IF public.private_card_effect_filter_matches_v1(p_room_id,v_card,v_owner,v_source_user,coalesce(v_step->'match','{}'::jsonb)) THEN
         v_matched:=true; EXIT;
       END IF;
     END LOOP;
     SELECT coalesce(jsonb_agg(e.value ORDER BY e.ordinality) FILTER(WHERE e.ordinality>v_examined),'[]'::jsonb)
       INTO v_deck FROM jsonb_array_elements(v_data) WITH ORDINALITY e(value,ordinality);
     UPDATE public.room_player_game_states SET deck_order=v_deck,updated_at=now() WHERE room_id=p_room_id AND user_id=v_owner;
     v_data:=jsonb_build_object('revealed',v_selected,
       'matched',CASE WHEN v_matched THEN jsonb_build_array(v_selected->(jsonb_array_length(v_selected)-1)) ELSE '[]'::jsonb END,
       'matched_count',CASE WHEN v_matched THEN 1 ELSE 0 END);
     v_vars:=jsonb_set(v_vars,ARRAY[v_step->>'saveAs'],v_data,true);
     IF jsonb_array_length(coalesce(v_selected,'[]'::jsonb))=0 THEN
       UPDATE public.private_card_effect_runs_v1 SET variables=v_vars,step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
       CONTINUE;
     END IF;
     v_waiting:=jsonb_build_object('kind','sequence','cards',v_selected,'index',0,'chooser_user_id',v_owner,'save_as',v_step->>'saveAs');
     v_pending:=jsonb_build_object('type','card_effect_reveal_sequence','effect_id',v_effect_id,'chooser_user_id',v_owner,
       'prompt','덱 위에서 한 장씩 공개합니다. 공개한 카드를 확인한 뒤 다음 카드를 진행하세요.',
       'revealed_card',coalesce(v_selected->0->'card',v_selected->0),'revealed_count',1,
       'stop_after_match',v_matched);
     UPDATE public.private_card_effect_runs_v1 SET variables=v_vars,waiting=v_waiting,updated_at=now() WHERE room_id=p_room_id;
     UPDATE public.room_match_states SET pending_action=v_pending||jsonb_build_object('source_card',coalesce(v_effect_source_card,'{}'::jsonb),'source_card_name',coalesce(v_effect_source_card->>'name','')),state_version=state_version+1,
       last_action_label='카드 효과: 덱 공개를 진행 중입니다.' WHERE room_id=p_room_id;
     RETURN;

   ELSIF v_op='attach_cards' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'from',''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item); v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       IF coalesce(v_item->>'zone','')='remove_area' THEN
         UPDATE public.room_player_game_states SET remove_cards=public.private_card_effect_remove_from_array_v1(remove_cards,v_card->>'instance_id'),updated_at=now()
           WHERE room_id=p_room_id AND user_id=v_target_owner;
         UPDATE public.room_player_turn_boards SET remove_count=greatest(0,remove_count-1),updated_at=now()
           WHERE room_id=p_room_id AND user_id=v_target_owner;
       END IF;
       SELECT public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id) INTO v_current;
       IF v_current IS NULL THEN RAISE EXCEPTION '겹칠 카드의 현장 원본을 찾지 못했습니다.'; END IF;
       v_patch:=jsonb_build_object('under_cards',coalesce(v_current->'under_cards','[]'::jsonb)||jsonb_build_array(v_card-'rested'-'status'-'ap_bonus'-'summoned_this_turn'));
       PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_source_user,v_effect_source_instance_id,v_patch);
     END LOOP;

   ELSIF v_op='set_mislead_value' THEN
     v_current:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
     IF v_current IS NULL THEN RAISE EXCEPTION '미스리드 수치를 설정할 현장 카드를 찾지 못했습니다.'; END IF;
     v_amount:=coalesce(nullif(v_step->>'value','')::integer,0);
     IF v_amount<0 OR v_amount>3 THEN RAISE EXCEPTION '미스리드 수치는 0~3 범위여야 합니다.'; END IF;
     PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_source_user,v_effect_source_instance_id,
       jsonb_build_object('mislead_value',v_amount));

   ELSIF v_op='grant_keyword' THEN
     v_target_owner:=v_source_user;
     IF replace(coalesce(v_step->>'target',''),'vars.','')='source_character' THEN
       v_card:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
       IF v_card IS NULL THEN RAISE EXCEPTION '키워드를 부여할 효과 발동 캐릭터를 찾을 수 없습니다.'; END IF;
       v_data:=jsonb_build_array(jsonb_build_object('owner_user_id',v_source_user,'zone','field','instance_id',v_effect_source_instance_id,'card',v_card));
     ELSIF nullif(v_step->>'target','') IS NOT NULL THEN
       v_path:=string_to_array(replace(v_step->>'target','vars.',''),'.');
       v_data:=v_vars #> v_path;
     ELSE
       v_card:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
       IF v_card IS NULL THEN RAISE EXCEPTION '키워드를 부여할 효과 발동 캐릭터를 찾을 수 없습니다.'; END IF;
       v_data:=jsonb_build_array(jsonb_build_object('owner_user_id',v_source_user,'zone','field','instance_id',v_effect_source_instance_id,'card',v_card));
     END IF;
     v_keyword:=coalesce(v_step->>'keyword','');
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item);
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_source_user);
       IF nullif(v_card->>'instance_id','') IS NULL THEN CONTINUE; END IF;
       v_current:=public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_card->>'instance_id');
       IF v_current IS NULL THEN CONTINUE; END IF;
       v_selected:=coalesce(v_current->'dsl_keywords','[]'::jsonb);
       IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(v_selected) x(value)
         WHERE x.value->>'effect_id'=v_effect_id AND x.value->>'keyword'=v_keyword) THEN
         v_selected:=v_selected||jsonb_build_array(jsonb_build_object(
           'effect_id',v_effect_id,'keyword',v_keyword,
           'display_name_ko',nullif(v_step->>'displayNameKo',''),
           'expires_turn_number',(SELECT turn_number FROM public.room_match_states WHERE room_id=p_room_id)
         ));
         PERFORM public.private_card_effect_patch_card_v1(
           p_room_id,v_target_owner,v_card->>'instance_id',jsonb_build_object('dsl_keywords',v_selected)
         );
       END IF;
     END LOOP;

   ELSIF v_op='modify_stat' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
     v_amount:=coalesce((v_step->>'amount')::integer,0);
     -- "source_character" is a built-in target: resolve the effect's source
     -- card directly instead of looking for a nonexistent vars.source_character.
     IF replace(coalesce(v_step->>'target',''),'vars.','')='source_character' THEN
       v_current:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
       IF v_current IS NULL THEN
         RAISE EXCEPTION 'AP를 변경할 효과 발동 캐릭터를 찾지 못했습니다.';
       END IF;
       v_data:=jsonb_build_array(jsonb_build_object(
         'owner_user_id',v_source_user,'zone','field',
         'instance_id',v_effect_source_instance_id,'card',v_current
       ));
     ELSE
       v_data:=v_vars #> v_path;
     END IF;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
       v_card:=coalesce(v_item->'card',v_item); v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_source_user);
       v_current:=public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_card->>'instance_id');
       IF v_current IS NOT NULL AND v_step->>'stat'='ap' THEN
         v_new_ap:=coalesce(nullif(v_current->>'ap_bonus','')::numeric,0)+v_amount;
         PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',jsonb_build_object('ap_bonus',v_new_ap));
       ELSIF v_current IS NOT NULL AND v_step->>'stat'='level' THEN
         PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',
           jsonb_build_object('level_bonus',coalesce(nullif(v_current->>'level_bonus','')::numeric,0)+v_amount,
             'dsl_temporary_level_bonus',coalesce(nullif(v_current->>'dsl_temporary_level_bonus','')::numeric,0)+v_amount));
       END IF;
     END LOOP;

   ELSIF v_op='offer_reaction' THEN
     v_waiting:=jsonb_build_object('kind','reaction','save_as',v_step->>'saveAs',
       'choices',coalesce(v_step->'choices','[]'::jsonb),'chooser_user_id',v_owner);
     v_pending:=jsonb_build_object('type','card_effect_reaction','effect_id',v_effect_id,
       'reaction_id',nullif(v_step->>'reactionId',''),
       'chooser_user_id',v_owner,'prompt',coalesce(v_step->>'prompt','효과를 발동할까요?'),
       'choices',coalesce(v_step->'choices','[]'::jsonb),'source_instance_id',v_effect_source_instance_id);
     UPDATE public.private_card_effect_runs_v1 SET waiting=v_waiting,updated_at=now() WHERE room_id=p_room_id;
     UPDATE public.room_match_states SET pending_action=v_pending||jsonb_build_object('source_card',coalesce(v_effect_source_card,'{}'::jsonb),'source_card_name',coalesce(v_effect_source_card->>'name','')),state_version=state_version+1,
       last_action_label='카드 효과: 반응 여부를 기다립니다.' WHERE room_id=p_room_id;
     RETURN;

   ELSIF v_op='pay_cost' THEN
     IF v_step->>'cost'='sleep_partner' THEN
       SELECT * INTO v_board FROM public.room_player_turn_boards
         WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
       IF coalesce(v_board.partner_rested,false)
          OR (v_board.partner_mr_card IS NULL AND jsonb_array_length(coalesce(v_board.partner_non_mr_cards,'[]'::jsonb))=0) THEN
         RAISE EXCEPTION '슬립 비용으로 사용할 액티브 파트너가 없습니다.';
       END IF;
       UPDATE public.room_player_turn_boards SET
         partner_rested=true,
         partner_mr_card=CASE WHEN partner_mr_card IS NULL THEN NULL
           ELSE partner_mr_card||jsonb_build_object('rested',true,'status','rested') END,
         partner_non_mr_cards=coalesce((
           SELECT jsonb_agg(CASE WHEN e.ordinality=1 THEN e.value||jsonb_build_object('rested',true,'status','rested') ELSE e.value END ORDER BY e.ordinality)
           FROM jsonb_array_elements(coalesce(partner_non_mr_cards,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)
         ),'[]'::jsonb),
         updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_owner;
     ELSIF v_step->>'cost'='sleep_source_character' THEN
       v_current:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
       IF v_current IS NULL OR NOT public.private_card_effect_is_active_v1(v_current) THEN
         RAISE EXCEPTION '비용으로 슬립시킬 효과 발동 카드가 액티브 상태가 아닙니다.';
       END IF;
       PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_source_user,v_effect_source_instance_id,jsonb_build_object('rested',true,'status','rested'));
     ELSIF v_step->>'cost'='sleep_selected_character' THEN
       v_path:=string_to_array(replace(coalesce(v_step->>'targetVariable',''),'vars.',''),'.');
       v_data:=v_vars #> v_path;
       v_item:=v_data->0; v_card:=coalesce(v_item->'card',v_item);
       IF v_item IS NULL OR v_card->>'instance_id' IS NULL THEN RAISE EXCEPTION '슬립 비용으로 사용할 캐릭터를 선택해 주세요.'; END IF;
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       v_current:=public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_card->>'instance_id');
       IF v_current IS NULL OR NOT public.private_card_effect_is_active_v1(v_current) THEN RAISE EXCEPTION '슬립 비용 캐릭터는 액티브 상태여야 합니다.'; END IF;
       PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_target_owner,v_card->>'instance_id',jsonb_build_object('rested',true,'status','rested'));
     ELSE
       RAISE EXCEPTION '지원하지 않는 카드 효과 비용입니다.';
     END IF;


   ELSIF v_op='remove_all_field_characters' THEN
     FOR v_target_owner IN
       SELECT rp.user_id FROM public.room_players rp
       WHERE rp.room_id=p_room_id ORDER BY rp.seat
     LOOP
       SELECT * INTO v_board FROM public.room_player_turn_boards
       WHERE room_id=p_room_id AND user_id=v_target_owner FOR UPDATE;
       FOR v_item IN
         SELECT value FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb))
       LOOP
         v_card:=v_item;
         IF public.private_card_effect_is_character_v1(v_card) THEN
           PERFORM public.private_card_effect_move_card_v1(
             p_room_id,v_target_owner,'field',v_card,'remove_area',v_target_owner
           );
         END IF;
       END LOOP;
     END LOOP;


   ELSIF v_op='remove_top_evidence_silently' THEN
     SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     v_data:=coalesce(v_game.evidence_cards,'[]'::jsonb);
     v_n:=jsonb_array_length(v_data);
     IF v_n>0 THEN
       v_card:=v_data->(v_n-1);
       SELECT coalesce(jsonb_agg(e.value ORDER BY e.ordinality)
         FILTER (WHERE e.ordinality<v_n),'[]'::jsonb)
         INTO v_remaining FROM jsonb_array_elements(v_data) WITH ORDINALITY e(value,ordinality);
       UPDATE public.room_player_game_states SET
         evidence_cards=v_remaining,
         remove_cards=coalesce(remove_cards,'[]'::jsonb)||jsonb_build_array(v_card||jsonb_build_object('face_up',true)),
         updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_owner;
       UPDATE public.room_player_turn_boards SET
         evidence_count=greatest(0,evidence_count-1),
         remove_count=remove_count+1,updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_owner;
       IF v_effect_id='card-0249-end-turn-swap-evidence' THEN
         UPDATE public.room_match_states
           SET state_version=state_version+1,
               last_action_label=format(
                 'ID:0249 효과: 증거 맨 위 카드 %s를 리무브했습니다.',
                 coalesce(v_card->>'key','카드')
               )
         WHERE room_id=p_room_id;
       END IF;
     ELSIF v_effect_id='card-0249-end-turn-swap-evidence' THEN
       UPDATE public.room_match_states
         SET state_version=state_version+1,
             last_action_label='ID:0249 효과: 증거 에이리어가 비어 있어 리무브를 건너뛰었습니다.'
       WHERE room_id=p_room_id;
     END IF;

   ELSIF v_op='move_source_to_remove_area' THEN
     v_current:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
     IF v_current IS NOT NULL THEN
       PERFORM public.private_card_effect_move_card_v1(p_room_id,v_source_user,'field',v_current,'remove_area',v_source_user);
     END IF;

   ELSIF v_op='move_source_to_faceup_evidence' THEN
     v_current:=public.private_card_effect_get_card_v1(p_room_id,v_source_user,v_effect_source_instance_id);
     IF v_current IS NOT NULL THEN
       PERFORM public.private_card_effect_move_card_v1(p_room_id,v_source_user,'field',v_current,'evidence_area',v_source_user);
       IF v_effect_id='card-0249-end-turn-swap-evidence' THEN
         UPDATE public.room_match_states
           SET state_version=state_version+1,
               last_action_label='ID:0249 효과: 발동한 범인 카드를 앞면 증거로 이동했습니다.'
         WHERE room_id=p_room_id;
       END IF;
     END IF;

   ELSIF v_op='remove_top_deck_cards_and_refresh_excluding_source_if_empty' THEN
     SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     v_deck:=coalesce(v_game.deck_order,'[]'::jsonb);
     v_selected:=coalesce(v_game.remove_cards,'[]'::jsonb);
     v_n:=greatest(0,coalesce((v_step->>'count')::integer,5));
     FOR v_i IN 1..v_n LOOP
       EXIT WHEN jsonb_array_length(coalesce(v_deck,'[]'::jsonb))=0;
       v_card:=v_deck->0;
       v_deck:=coalesce((SELECT jsonb_agg(e.value ORDER BY e.ordinality)
         FROM jsonb_array_elements(v_deck) WITH ORDINALITY e(value,ordinality)
         WHERE e.ordinality>1),'[]'::jsonb);
       v_selected:=v_selected||jsonb_build_array(v_card);
     END LOOP;
     v_data:='[]'::jsonb;
     v_remaining:='[]'::jsonb;
     FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_selected,'[]'::jsonb)) LOOP
       IF v_item->>'instance_id' IS DISTINCT FROM v_effect_source_instance_id THEN
         v_data:=v_data||jsonb_build_array(v_item);
       ELSE
         v_remaining:=v_remaining||jsonb_build_array(v_item);
       END IF;
     END LOOP;
     UPDATE public.room_player_game_states SET deck_order=v_deck,remove_cards=v_selected,updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_owner;
     UPDATE public.room_player_turn_boards SET remove_count=jsonb_array_length(v_selected),updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_owner;
     IF jsonb_array_length(coalesce(v_deck,'[]'::jsonb))=0
        AND jsonb_array_length(coalesce(v_data,'[]'::jsonb))>0 THEN
       SELECT coalesce(jsonb_agg(e.value ORDER BY random()),'[]'::jsonb) INTO v_deck
         FROM jsonb_array_elements(v_data) e(value);
       UPDATE public.room_player_game_states SET deck_order=v_deck,remove_cards=v_remaining,updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_owner;
       UPDATE public.room_player_turn_boards SET remove_count=jsonb_array_length(v_remaining),updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_owner;
       SELECT rp.user_id INTO v_target_owner FROM public.room_players rp
         WHERE rp.room_id=p_room_id AND rp.user_id<>v_owner ORDER BY rp.seat LIMIT 1;
       IF v_target_owner IS NOT NULL THEN
         SELECT * INTO v_game FROM public.room_player_game_states
           WHERE room_id=p_room_id AND user_id=v_target_owner FOR UPDATE;
         v_card:=coalesce(v_game.deck_order->0,'{}'::jsonb);
         IF v_card ? 'instance_id' THEN
           UPDATE public.room_player_game_states SET
             deck_order=coalesce((SELECT jsonb_agg(e.value ORDER BY e.ordinality)
               FROM jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)
               WHERE e.ordinality>1),'[]'::jsonb),
             evidence_cards=coalesce(v_game.evidence_cards,'[]'::jsonb)||jsonb_build_array(v_card),
             updated_at=now()
             WHERE room_id=p_room_id AND user_id=v_target_owner;
           UPDATE public.room_player_turn_boards SET evidence_count=evidence_count+1,updated_at=now()
             WHERE room_id=p_room_id AND user_id=v_target_owner;
         END IF;
       END IF;
     END IF;

   ELSIF v_op='remove_top_deck_cards_and_refresh_if_empty' THEN
     SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     v_deck:=coalesce(v_game.deck_order,'[]'::jsonb);
     v_selected:=coalesce(v_game.remove_cards,'[]'::jsonb);
     v_n:=greatest(0,coalesce((v_step->>'count')::integer,5));
     FOR v_i IN 1..v_n LOOP
       EXIT WHEN jsonb_array_length(coalesce(v_deck,'[]'::jsonb))=0;
       v_card:=v_deck->0;
       v_deck:=coalesce((SELECT jsonb_agg(e.value ORDER BY e.ordinality)
         FROM jsonb_array_elements(v_deck) WITH ORDINALITY e(value,ordinality)
         WHERE e.ordinality>1),'[]'::jsonb);
       v_selected:=v_selected||jsonb_build_array(v_card);
     END LOOP;
     UPDATE public.room_player_game_states SET deck_order=v_deck,remove_cards=v_selected,updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_owner;
     UPDATE public.room_player_turn_boards SET remove_count=jsonb_array_length(v_selected),updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_owner;
     IF jsonb_array_length(coalesce(v_deck,'[]'::jsonb))=0 AND jsonb_array_length(coalesce(v_selected,'[]'::jsonb))>0 THEN
       SELECT coalesce(jsonb_agg(e.value ORDER BY random()),'[]'::jsonb) INTO v_deck
         FROM jsonb_array_elements(v_selected) e(value);
       UPDATE public.room_player_game_states SET deck_order=v_deck,remove_cards='[]'::jsonb,updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_owner;
       UPDATE public.room_player_turn_boards SET remove_count=0,updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_owner;
       SELECT rp.user_id INTO v_target_owner FROM public.room_players rp
         WHERE rp.room_id=p_room_id AND rp.user_id<>v_owner ORDER BY rp.seat LIMIT 1;
       IF v_target_owner IS NOT NULL THEN
         SELECT * INTO v_game FROM public.room_player_game_states
           WHERE room_id=p_room_id AND user_id=v_target_owner FOR UPDATE;
         v_card:=coalesce(v_game.deck_order->0,'{}'::jsonb);
         IF v_card ? 'instance_id' THEN
           UPDATE public.room_player_game_states SET
             deck_order=coalesce((SELECT jsonb_agg(e.value ORDER BY e.ordinality)
               FROM jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)
               WHERE e.ordinality>1),'[]'::jsonb),
             evidence_cards=coalesce(v_game.evidence_cards,'[]'::jsonb)||jsonb_build_array(v_card),
             updated_at=now()
             WHERE room_id=p_room_id AND user_id=v_target_owner;
           UPDATE public.room_player_turn_boards SET evidence_count=evidence_count+1,updated_at=now()
             WHERE room_id=p_room_id AND user_id=v_target_owner;
         END IF;
       END IF;
     END IF;

   ELSIF v_op='remove_contact_target_from_context' THEN
     v_target_owner:=nullif(v_effect_context#>>'{contact,target_user_id}','')::uuid;
     v_contact_instance:=coalesce(nullif(v_effect_context#>>'{contact,target_instance_id}',''),
       nullif(v_effect_context#>>'{contact,target_id}',''));
     IF v_target_owner IS NOT NULL AND v_contact_instance IS NOT NULL THEN
       v_card:=public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_contact_instance);
       IF v_card IS NOT NULL THEN
         PERFORM public.private_card_effect_move_card_v1(p_room_id,v_target_owner,'field',v_card,'remove_area',v_target_owner);
       END IF;
     END IF;
     UPDATE public.private_card_effect_runs_v1
       SET context=jsonb_set(coalesce(context,'{}'::jsonb),'{clear_resume_pending}','true'::jsonb,true),
           updated_at=now()
       WHERE room_id=p_room_id;

   ELSIF v_op='remove_contact_target' THEN
     SELECT pending_action INTO v_pending FROM public.room_match_states
       WHERE room_id=p_room_id FOR UPDATE;
     IF v_pending->>'type'='character_contact'
        AND coalesce(v_pending->>'attacker_instance_id',v_pending->>'attacker_id')=v_effect_source_instance_id
        AND nullif(v_pending->>'target_instance_id','') IS NOT NULL THEN
       v_target_owner:=nullif(v_pending->>'target_user_id','')::uuid;
       v_card:=public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_pending->>'target_instance_id');
       IF v_card IS NOT NULL THEN
         PERFORM public.private_card_effect_move_card_v1(p_room_id,v_target_owner,'field',v_card,'remove_area',v_target_owner);
       END IF;
       UPDATE public.room_match_states SET pending_action=NULL,state_version=state_version+1,
         last_action_label='카드 효과: 컨택한 캐릭터가 리무브되어 컨택이 종료되었습니다.'
         WHERE room_id=p_room_id;
     END IF;

   ELSIF v_op='remove_all_deck_and_refresh' THEN
     SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     v_selected:=coalesce(v_game.remove_cards,'[]'::jsonb)||coalesce(v_game.deck_order,'[]'::jsonb);
     SELECT coalesce(jsonb_agg(e.value ORDER BY random()),'[]'::jsonb)
       INTO v_deck FROM jsonb_array_elements(coalesce(v_selected,'[]'::jsonb)) e(value);
     UPDATE public.room_player_game_states
       SET deck_order=v_deck,remove_cards='[]'::jsonb,updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_owner;
     UPDATE public.room_player_turn_boards SET remove_count=0,updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_owner;
     SELECT rp.user_id INTO v_target_owner
       FROM public.room_players rp WHERE rp.room_id=p_room_id AND rp.user_id<>v_owner
       ORDER BY rp.seat LIMIT 1;
     IF v_target_owner IS NOT NULL THEN
       SELECT * INTO v_game FROM public.room_player_game_states
         WHERE room_id=p_room_id AND user_id=v_target_owner FOR UPDATE;
       v_card:=coalesce(v_game.deck_order->0,'{}'::jsonb);
       IF v_card ? 'instance_id' THEN
         UPDATE public.room_player_game_states SET
           deck_order=coalesce((
             SELECT jsonb_agg(e.value ORDER BY e.ordinality)
             FROM jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)
             WHERE e.ordinality>1
           ),'[]'::jsonb),
           evidence_cards=coalesce(v_game.evidence_cards,'[]'::jsonb)||jsonb_build_array(v_card),
           updated_at=now()
         WHERE room_id=p_room_id AND user_id=v_target_owner;
         UPDATE public.room_player_turn_boards SET evidence_count=evidence_count+1,updated_at=now()
           WHERE room_id=p_room_id AND user_id=v_target_owner;
       END IF;
     END IF;

   ELSIF v_op='reveal_all_evidence' THEN
     UPDATE public.room_player_game_states g
       SET evidence_cards=coalesce((
         SELECT jsonb_agg(e.value||jsonb_build_object('face_up',true) ORDER BY e.ordinality)
         FROM jsonb_array_elements(coalesce(g.evidence_cards,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)
       ),'[]'::jsonb),updated_at=now()
       WHERE g.room_id=p_room_id AND g.user_id=v_owner;

   ELSIF v_op='move_top_file_cards' THEN
     SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     v_data:=coalesce(v_game.file_cards,'[]'::jsonb);
     v_selected:='[]'::jsonb;
     v_selected_ids:='{}'::text[];
     v_n:=greatest(0,coalesce((v_step->>'count')::integer,1));
     FOR v_i IN REVERSE jsonb_array_length(v_data)..1 LOOP
       v_card:=v_data->(v_i-1);
       IF lower(coalesce(v_card->>'card_type',v_card->>'type','')) NOT IN ('partner','파트너','パートナー')
          AND cardinality(v_selected_ids)<v_n THEN
         v_selected:=jsonb_build_array(v_card)||v_selected;
         v_selected_ids:=array_append(v_selected_ids,coalesce(v_card->>'instance_id',''));
       END IF;
     END LOOP;
     IF jsonb_array_length(v_selected)>0 THEN
       SELECT coalesce(jsonb_agg(e.value ORDER BY e.ordinality)
         FILTER (WHERE NOT (coalesce(e.value->>'instance_id','')=ANY(v_selected_ids))),'[]'::jsonb)
         INTO v_remaining FROM jsonb_array_elements(v_data) WITH ORDINALITY e(value,ordinality);
       IF coalesce(v_step->>'to','hand')='remove_area' THEN
         UPDATE public.room_player_game_states SET file_cards=v_remaining,
           remove_cards=coalesce(remove_cards,'[]'::jsonb)||v_selected,updated_at=now()
           WHERE room_id=p_room_id AND user_id=v_owner;
         UPDATE public.room_player_turn_boards SET
           file_count=greatest(0,file_count-jsonb_array_length(v_selected)),
           remove_count=remove_count+jsonb_array_length(v_selected),updated_at=now()
           WHERE room_id=p_room_id AND user_id=v_owner;
       ELSE
         UPDATE public.room_player_game_states SET file_cards=v_remaining,
           hand=coalesce(hand,'[]'::jsonb)||v_selected,updated_at=now()
           WHERE room_id=p_room_id AND user_id=v_owner;
         UPDATE public.room_player_turn_boards SET
           file_count=greatest(0,file_count-jsonb_array_length(v_selected)),updated_at=now()
           WHERE room_id=p_room_id AND user_id=v_owner;
       END IF;
     END IF;

   ELSIF v_op='set_next_hint_disabled' THEN
     UPDATE public.room_player_turn_boards
       SET next_hint_used=true,next_hint_pending=false,updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_owner;

   ELSIF v_op='draw_cards' THEN
     IF nullif(v_step->>'countFrom','') IS NOT NULL THEN
       v_path:=string_to_array(replace(v_step->>'countFrom','vars.',''),'.');
       v_data:=v_vars #> v_path;
       v_n:=CASE WHEN jsonb_typeof(v_data)='array' THEN jsonb_array_length(v_data)
                 WHEN jsonb_typeof(v_data)='number' THEN (v_data#>>'{}')::integer ELSE 0 END;
     ELSE
       v_n:=coalesce((v_step->>'count')::integer,1);
     END IF;
     FOR v_i IN 1..greatest(0,v_n) LOOP
       PERFORM public.draw_private_turn_card(p_room_id,v_owner,coalesce(v_step->>'destination','hand'));
     END LOOP;

   ELSIF v_op='gain_evidence' THEN
     v_target_owner:=v_owner;
     IF v_step->>'targetOwner'='opponent' THEN
       SELECT user_id INTO v_target_owner FROM public.room_players
       WHERE room_id=p_room_id AND user_id<>v_owner ORDER BY seat LIMIT 1;
     END IF;
     FOR v_i IN 1..coalesce((v_step->>'count')::integer,1) LOOP
       v_card:=public.draw_private_turn_card(p_room_id,v_target_owner,'evidence');
       IF coalesce(nullif(v_step->>'faceUp','')::boolean,false)
          AND coalesce(v_card->>'instance_id','')<>'' THEN
         UPDATE public.room_player_game_states g
         SET evidence_cards=coalesce((
           SELECT jsonb_agg(
             CASE
               WHEN e.value->>'instance_id'=v_card->>'instance_id'
                 THEN e.value||jsonb_build_object('face_up',true)
               ELSE e.value
             END
             ORDER BY e.ordinality
           )
           FROM jsonb_array_elements(coalesce(g.evidence_cards,'[]'::jsonb))
             WITH ORDINALITY e(value,ordinality)
         ),'[]'::jsonb),
         updated_at=now()
         WHERE g.room_id=p_room_id AND g.user_id=v_target_owner;
       END IF;
     END LOOP;

   ELSIF v_op='mark_keyword_activated' THEN
     SELECT turn_number INTO v_turn FROM public.room_match_states WHERE room_id=p_room_id;
     v_turn:=coalesce(nullif(v_effect_context->>'turn_number','')::integer,v_turn);
     PERFORM public.private_card_effect_patch_card_v1(p_room_id,v_source_user,v_effect_source_instance_id,
       jsonb_build_object('haya_activated_turn_number',v_turn));

   ELSIF v_op='ready_cards_that_used_keyword' THEN
     v_turn:=coalesce(nullif(v_effect_context->>'ending_turn_number','')::integer,
       nullif(v_effect_context->>'turn_number','')::integer,v_match.turn_number);
     UPDATE public.room_player_turn_boards b
       SET field_cards=coalesce((SELECT jsonb_agg(
         CASE WHEN coalesce(nullif(e.value->>'haya_activated_turn_number','')::integer,-1)=v_turn
           THEN e.value||jsonb_build_object('rested',false,'status','active')
           ELSE e.value END ORDER BY e.ordinality)
         FROM jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)),'[]'::jsonb),
         partner_mr_card=CASE WHEN coalesce(nullif(b.partner_mr_card->>'haya_activated_turn_number','')::integer,-1)=v_turn
           THEN b.partner_mr_card||jsonb_build_object('rested',false,'status','active') ELSE b.partner_mr_card END,
         updated_at=now()
       WHERE b.room_id=p_room_id AND b.user_id=v_source_user;

   ELSIF v_op='shuffle_deck' THEN
     SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     SELECT coalesce(jsonb_agg(e.value ORDER BY random()),'[]'::jsonb) INTO v_data
       FROM jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb)) e(value);
     UPDATE public.room_player_game_states SET deck_order=v_data,updated_at=now() WHERE room_id=p_room_id AND user_id=v_owner;

   ELSIF v_op IN ('set_continuous_stat','set_continuous_keyword') THEN
     NULL;

   ELSIF v_op='modify_lp' THEN
     RAISE EXCEPTION '현재 게임 상태에 LP 수치 저장 필드가 없어 modify_lp 명령을 실행할 수 없습니다. 기존 미스리드 규칙을 사용해 주세요.';

   ELSE
     RAISE EXCEPTION '허용되지 않은 카드 효과 실행 명령: %',coalesce(v_op,'(없음)');
   END IF;

   UPDATE public.private_card_effect_runs_v1 SET step_index=step_index+1,updated_at=now() WHERE room_id=p_room_id;
 END LOOP;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.private_card_effect_start_event_v1(p_room_id uuid, p_actor_user_id uuid, p_source_user_id uuid, p_source_card jsonb, p_trigger_event text, p_context jsonb DEFAULT '{}'::jsonb, p_only_effect_id text DEFAULT NULL::text, p_require_match boolean DEFAULT false)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
 v_catalog jsonb;
 v_def jsonb;
 v_queue jsonb:='[]'::jsonb;
 v_context jsonb;
 v_turn integer;
 v_existing jsonb;
 v_used jsonb;
 v_effect_id text;
 v_watch_card jsonb;
 v_watch_board public.room_player_turn_boards%rowtype;
 v_watch_actor uuid;
 v_watch_used jsonb;
 v_scope text;
BEGIN
 IF EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   IF p_require_match THEN RAISE EXCEPTION '다른 카드 효과가 아직 처리 중입니다.'; END IF;
   RETURN false;
 END IF;
 SELECT definitions INTO v_catalog FROM public.private_card_effect_catalog_v1 WHERE catalog_id='main';
 SELECT turn_number INTO v_turn FROM public.room_match_states WHERE room_id=p_room_id;
 v_context:=coalesce(p_context,'{}'::jsonb)||jsonb_build_object(
   'source_card',coalesce(p_source_card,'{}'::jsonb),'turn_number',v_turn
 );

 FOR v_def IN
   SELECT d.value
   FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb)) WITH ORDINALITY d(value,ordinality)
   WHERE d.value->'trigger'->>'event'=p_trigger_event
     AND coalesce((d.value->>'continuous')::boolean,false)=false
     AND (p_only_effect_id IS NULL OR d.value->>'effectId'=p_only_effect_id)
   ORDER BY d.ordinality
 LOOP
   v_effect_id:=v_def->>'effectId';
   v_scope:=CASE WHEN p_trigger_event='evidence.card_removed' THEN 'source' ELSE coalesce(v_def->'trigger'->>'scope','source') END;
   IF v_scope='field_watch' THEN
     IF coalesce(p_context->>'skip_field_watch','false')='true' THEN CONTINUE; END IF;
     IF p_trigger_event NOT IN ('character.entered_field','character.contact_started','character.acted','character.removed_from_field','event.played','evidence.card_removed','hand.card_revealed_for_cost','player.turn_ended','event.resolved') THEN CONTINUE; END IF;
     FOR v_watch_board IN
       SELECT * FROM public.room_player_turn_boards
       WHERE room_id=p_room_id
         AND (nullif(p_context->>'watch_user_id','') IS NULL OR user_id=(p_context->>'watch_user_id')::uuid)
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
         v_watch_used:=coalesce(v_existing->'dsl_effect_uses','[]'::jsonb);
         IF EXISTS(
           SELECT 1 FROM jsonb_array_elements(v_watch_used) u(value)
           WHERE u.value->>'effect_id'=v_effect_id
             AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_turn
         ) THEN CONTINUE; END IF;
         v_watch_used:=v_watch_used||jsonb_build_array(jsonb_build_object('effect_id',v_effect_id,'turn_number',v_turn));
         PERFORM public.private_card_effect_patch_card_v1(
           p_room_id,v_watch_actor,v_watch_card->>'instance_id',
           jsonb_build_object('dsl_effect_uses',v_watch_used)
         );
       END IF;
       v_queue:=v_queue||jsonb_build_array(jsonb_build_object(
         '__definition',v_def,'__actor_user_id',v_watch_actor,'__source_user_id',v_watch_actor,
         '__source_instance_id',v_watch_card->>'instance_id','__source_card',v_watch_card,'__context',v_context
       ));
     END LOOP;
     END LOOP;
   ELSE
     IF coalesce(p_context->>'source_area','field')='partner'
        AND NOT coalesce((v_def->>'allowPartnerArea')::boolean,false) THEN
       CONTINUE;
     END IF;
     IF coalesce((p_source_card->>'dsl_original_abilities_disabled')::boolean,false)
         OR NOT public.private_card_effect_matches_id_v1(coalesce(p_source_card,'{}'::jsonb),coalesce(v_def->'cardIds','[]'::jsonb)) THEN
       CONTINUE;
     END IF;
     IF NOT public.private_card_effect_conditions_match_v1(
       p_room_id,p_actor_user_id,p_source_user_id,p_source_card,v_context,
       '{}'::jsonb,coalesce(v_def->'conditions','[]'::jsonb)
     ) THEN CONTINUE; END IF;
     -- Case/event cards are synthetic sources (case:<event_key>) rather than
     -- field cards. Their once-per-turn use is tracked transactionally by
     -- perform_private_turn_action_v2 in room_player_turn_boards.case_effect_uses.
     -- Do not try to look them up or write dsl_effect_uses on a non-existent card.
     IF coalesce((v_def->>'oncePerTurn')::boolean,false)
        AND p_trigger_event <> 'case.activated_ability' THEN
       v_existing:=public.private_card_effect_get_card_v1(p_room_id,p_source_user_id,p_source_card->>'instance_id');
       v_used:=coalesce(v_existing->'dsl_effect_uses','[]'::jsonb);
       IF EXISTS(
         SELECT 1 FROM jsonb_array_elements(v_used) u(value)
         WHERE u.value->>'effect_id'=v_effect_id
           AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_turn
       ) THEN CONTINUE; END IF;
       IF v_existing IS NULL THEN RAISE EXCEPTION '턴당 1회 효과의 원본 카드를 찾을 수 없습니다.'; END IF;
       v_used:=v_used||jsonb_build_array(jsonb_build_object('effect_id',v_effect_id,'turn_number',v_turn));
       PERFORM public.private_card_effect_patch_card_v1(
         p_room_id,p_source_user_id,p_source_card->>'instance_id',jsonb_build_object('dsl_effect_uses',v_used)
       );
     END IF;
     v_queue:=v_queue||jsonb_build_array(v_def);
   END IF;
 END LOOP;

 IF jsonb_array_length(v_queue)=0 THEN
   IF p_require_match THEN
     RAISE EXCEPTION '이 카드의 효과 조건이 충족되지 않았거나 이번 턴에 이미 사용했습니다.';
   END IF;
   IF p_trigger_event='event.played' THEN
     PERFORM public.private_card_effect_move_event_to_remove_v1(
       p_room_id,p_source_user_id,p_source_card->>'instance_id'
     );
   END IF;
   RETURN false;
 END IF;
 INSERT INTO public.private_card_effect_runs_v1(
   room_id,actor_user_id,source_user_id,source_instance_id,trigger_event,effect_queue,
   effect_index,step_index,variables,context,waiting,created_at,updated_at
 ) VALUES (
   p_room_id,p_actor_user_id,p_source_user_id,coalesce(p_source_card->>'instance_id',''),p_trigger_event,
   v_queue,0,0,'{}'::jsonb,v_context,NULL,now(),now()
 );
 PERFORM public.private_card_effect_run_v1(p_room_id);
 RETURN true;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.get_private_card_effect_activations_v1(p_room_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
 v_user uuid:=auth.uid();
 v_catalog jsonb;
 v_board public.room_player_turn_boards%rowtype;
 v_card jsonb;
 v_def jsonb;
 v_used jsonb;
 v_turn integer;
 v_items jsonb:='[]'::jsonb;
 v_locked jsonb:='[]'::jsonb;
 v_label text;
 v_context jsonb:='{}'::jsonb;
 v_conditions jsonb;
 v_required_file integer;
 v_file_count integer;
 v_required_phase text;
 v_case_card jsonb; v_case_key text; v_case_id text; v_case_name text;
BEGIN
 IF v_user IS NULL THEN RAISE EXCEPTION '로그인이 필요합니다.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.room_players WHERE room_id=p_room_id AND user_id=v_user) THEN
   RAISE EXCEPTION '이 방의 참가자가 아닙니다.';
 END IF;
 SELECT definitions INTO v_catalog FROM public.private_card_effect_catalog_v1 WHERE catalog_id='main';
 SELECT turn_number INTO v_turn FROM public.room_match_states WHERE room_id=p_room_id;
 SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_user;
 IF NOT FOUND THEN RAISE EXCEPTION '자신의 보드를 찾을 수 없습니다.'; END IF;
 -- Keep the activation list and FILE lock labels consistent with the shared FILE fact.
 v_file_count:=coalesce(v_board.file_count,0)
   + CASE WHEN coalesce(v_board.partner_assist_used,false) THEN 1 ELSE 0 END;

 IF EXISTS(SELECT 1 FROM public.room_match_states WHERE room_id=p_room_id AND pending_action IS NOT NULL)
    OR EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id)
    OR EXISTS(SELECT 1 FROM public.room_match_states WHERE room_id=p_room_id AND (game_over OR phase<>'playing')) THEN
   RETURN jsonb_build_object('activations','[]'::jsonb,'locked_activations','[]'::jsonb,'current_file_count',v_file_count);
 END IF;

 FOR v_card IN SELECT value FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) LOOP
   
   FOR v_def IN SELECT value FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb))
     WHERE value->'trigger'->>'event'='character.activated_ability'
        AND (
          public.private_card_effect_is_active_v1(v_card)
          OR (coalesce((value->>'allowRestedSource')::boolean,false) AND NOT (coalesce((v_card->>'stunned')::boolean,false) OR coalesce((v_card->>'stun')::boolean,false) OR coalesce((v_card->>'is_stunned')::boolean,false) OR lower(coalesce(v_card->>'status','')) IN ('stunned','stun','스턴')))
          OR (
            EXISTS (
              SELECT 1 FROM jsonb_array_elements(coalesce(value->'steps','[]'::jsonb)) step(value)
              WHERE step.value->>'op'='ready_source_character'
            )
            AND (
              coalesce((v_card->>'rested')::boolean,false)
              OR lower(coalesce(v_card->>'status','')) IN ('rested','sleep','slumber','sleeping','슬립')
            )
            AND NOT (
              coalesce((v_card->>'stunned')::boolean,false)
              OR coalesce((v_card->>'stun')::boolean,false)
              OR coalesce((v_card->>'is_stunned')::boolean,false)
              OR lower(coalesce(v_card->>'status','')) IN ('stunned','stun','스턴')
            )
          )
        )
       AND (
         NOT coalesce((value->>'requiresRestedOrStunnedSource')::boolean,false)
         OR public.private_card_effect_source_is_rested_or_stunned_v1(v_card)
       )
       AND NOT coalesce((v_card->>'dsl_original_abilities_disabled')::boolean,false)
        AND public.private_card_effect_matches_id_v1(v_card,coalesce(value->'cardIds','[]'::jsonb))
       AND coalesce((value->>'continuous')::boolean,false)=false
       AND (coalesce(value->>'activationTiming','')='any' OR EXISTS(
         SELECT 1 FROM public.room_match_states m WHERE m.room_id=p_room_id
          AND m.current_turn_user_id=v_user AND m.turn_step IN ('begin','file','main')
       ))
   LOOP
     IF coalesce((v_def->>'oncePerTurn')::boolean,false) THEN
       v_used:=coalesce(v_card->'dsl_effect_uses','[]'::jsonb);
       IF EXISTS(SELECT 1 FROM jsonb_array_elements(v_used) u(value)
         WHERE u.value->>'effect_id'=v_def->>'effectId'
           AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_turn) THEN CONTINUE; END IF;
     END IF;
     v_conditions:=coalesce(v_def->'conditions','[]'::jsonb);
     SELECT max((c.value->>'value')::integer) INTO v_required_file
     FROM jsonb_array_elements(v_conditions) c(value)
     WHERE c.value->>'fact'='player.file.count'
       AND c.value->>'operator'='greater_than_or_equal'
       AND coalesce(c.value->>'value','') ~ '^[0-9]+$';
     SELECT max(c.value->>'value') INTO v_required_phase
     FROM jsonb_array_elements(v_conditions) c(value)
     WHERE c.value->>'fact'='player.case_phase'
       AND c.value->>'operator'='equals';

     v_label:=coalesce(v_def->>'activationLabelKo',v_def->>'effectId','카드 효과');
     IF public.private_card_effect_conditions_match_v1(
       p_room_id,v_user,v_user,v_card,v_context,'{}'::jsonb,v_conditions
     ) THEN
       v_items:=v_items||jsonb_build_array(jsonb_build_object(
         'source_instance_id',v_card->>'instance_id',
         'source_card_key',v_card->>'key',
         'source_name',public.private_card_effect_name_v1(v_card),
         'effect_id',v_def->>'effectId',
         'label',v_label,'activation_timing',coalesce(v_def->>'activationTiming','turn'),
         'current_file_count',v_file_count,
         'required_file_count',v_required_file,
         'required_case_phase',v_required_phase
       ));
     ELSIF v_required_file IS NOT NULL AND v_file_count<v_required_file THEN
       -- Show a disabled status only when all other conditions pass and FILE is the blocker.
       IF public.private_card_effect_conditions_match_v1(
         p_room_id,v_user,v_user,v_card,v_context,'{}'::jsonb,
         coalesce((
           SELECT jsonb_agg(c.value)
           FROM jsonb_array_elements(v_conditions) c(value)
           WHERE c.value->>'fact' IS DISTINCT FROM 'player.file.count'
         ),'[]'::jsonb)
       ) THEN
         v_locked:=v_locked||jsonb_build_array(jsonb_build_object(
           'source_instance_id',v_card->>'instance_id',
           'source_card_key',v_card->>'key',
           'source_name',public.private_card_effect_name_v1(v_card),
           'effect_id',v_def->>'effectId',
           'label',v_label,'activation_timing',coalesce(v_def->>'activationTiming','turn'),
           'current_file_count',v_file_count,
           'required_file_count',v_required_file,
           'required_case_phase',v_required_phase
         ));
       END IF;
     END IF;
   END LOOP;
 END LOOP;
 IF v_board.partner_mr_card IS NOT NULL
    AND (
      public.private_card_effect_is_active_v1(v_board.partner_mr_card)
      OR EXISTS(
        SELECT 1 FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb)) c(value)
        WHERE c.value->'trigger'->>'event'='character.activated_ability'
          AND coalesce((c.value->>'allowPartnerArea')::boolean,false)
          AND coalesce((c.value->>'allowRestedSource')::boolean,false)
          AND NOT (coalesce((v_board.partner_mr_card->>'stunned')::boolean,false) OR coalesce((v_board.partner_mr_card->>'stun')::boolean,false) OR coalesce((v_board.partner_mr_card->>'is_stunned')::boolean,false) OR lower(coalesce(v_board.partner_mr_card->>'status','')) IN ('stunned','stun','스턴'))
          AND NOT coalesce((v_board.partner_mr_card->>'dsl_original_abilities_disabled')::boolean,false)
          AND public.private_card_effect_matches_id_v1(v_board.partner_mr_card,coalesce(c.value->'cardIds','[]'::jsonb))
      )
    ) THEN
   v_card:=v_board.partner_mr_card;
   FOR v_def IN SELECT value FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb))
     WHERE value->'trigger'->>'event'='character.activated_ability'
        AND (
          public.private_card_effect_is_active_v1(v_card)
          OR (coalesce((value->>'allowRestedSource')::boolean,false) AND NOT (coalesce((v_card->>'stunned')::boolean,false) OR coalesce((v_card->>'stun')::boolean,false) OR coalesce((v_card->>'is_stunned')::boolean,false) OR lower(coalesce(v_card->>'status','')) IN ('stunned','stun','스턴')))
          OR (
            EXISTS (
              SELECT 1 FROM jsonb_array_elements(coalesce(value->'steps','[]'::jsonb)) step(value)
              WHERE step.value->>'op'='ready_source_character'
            )
            AND (
              coalesce((v_card->>'rested')::boolean,false)
              OR lower(coalesce(v_card->>'status','')) IN ('rested','sleep','slumber','sleeping','슬립')
            )
            AND NOT (
              coalesce((v_card->>'stunned')::boolean,false)
              OR coalesce((v_card->>'stun')::boolean,false)
              OR coalesce((v_card->>'is_stunned')::boolean,false)
              OR lower(coalesce(v_card->>'status','')) IN ('stunned','stun','스턴')
            )
          )
        )
       AND coalesce((value->>'allowPartnerArea')::boolean,false)
       AND (
         NOT coalesce((value->>'requiresRestedOrStunnedSource')::boolean,false)
         OR public.private_card_effect_source_is_rested_or_stunned_v1(v_card)
       )
       AND NOT coalesce((v_card->>'dsl_original_abilities_disabled')::boolean,false)
        AND public.private_card_effect_matches_id_v1(v_card,coalesce(value->'cardIds','[]'::jsonb))
       AND coalesce((value->>'continuous')::boolean,false)=false
       AND (coalesce(value->>'activationTiming','')='any' OR EXISTS(
         SELECT 1 FROM public.room_match_states m WHERE m.room_id=p_room_id
          AND m.current_turn_user_id=v_user AND m.turn_step IN ('begin','file','main')
       ))
   LOOP
     IF coalesce((v_def->>'oncePerTurn')::boolean,false) THEN
       v_used:=coalesce(v_card->'dsl_effect_uses','[]'::jsonb);
       IF EXISTS(SELECT 1 FROM jsonb_array_elements(v_used) u(value)
         WHERE u.value->>'effect_id'=v_def->>'effectId'
           AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_turn) THEN CONTINUE; END IF;
     END IF;
     v_conditions:=coalesce(v_def->'conditions','[]'::jsonb);
     IF public.private_card_effect_conditions_match_v1(p_room_id,v_user,v_user,v_card,v_context,'{}'::jsonb,v_conditions) THEN
       v_items:=v_items||jsonb_build_array(jsonb_build_object(
         'source_instance_id',v_card->>'instance_id',
         'source_card_key',v_card->>'key',
         'source_name',public.private_card_effect_name_v1(v_card),
         'effect_id',v_def->>'effectId',
         'label',coalesce(v_def->>'activationLabelKo',v_def->>'effectId','카드 효과'),
         'activation_timing',coalesce(v_def->>'activationTiming','turn'),
         'current_file_count',v_file_count
       ));
     END IF;
   END LOOP;
 END IF;


 FOR v_card IN
   SELECT value
   FROM jsonb_array_elements(coalesce(v_board.partner_non_mr_cards,'[]'::jsonb))
 LOOP
   IF NOT public.private_card_effect_is_active_v1(v_card)
      AND NOT EXISTS(
        SELECT 1 FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb)) c(value)
        WHERE c.value->'trigger'->>'event'='character.activated_ability'
          AND coalesce((c.value->>'allowPartnerArea')::boolean,false)
          AND coalesce((c.value->>'allowRestedSource')::boolean,false)
          AND NOT (coalesce((v_card->>'stunned')::boolean,false) OR coalesce((v_card->>'stun')::boolean,false) OR coalesce((v_card->>'is_stunned')::boolean,false) OR lower(coalesce(v_card->>'status','')) IN ('stunned','stun','스턴'))
          AND NOT coalesce((v_card->>'dsl_original_abilities_disabled')::boolean,false)
          AND public.private_card_effect_matches_id_v1(v_card,coalesce(c.value->'cardIds','[]'::jsonb))
      ) THEN
     CONTINUE;
   END IF;

   FOR v_def IN
     SELECT value
     FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb))
     WHERE value->'trigger'->>'event'='character.activated_ability'
       AND coalesce((value->>'allowPartnerArea')::boolean,false)
       AND (
         NOT coalesce((value->>'requiresRestedOrStunnedSource')::boolean,false)
         OR public.private_card_effect_source_is_rested_or_stunned_v1(v_card)
       )
       AND NOT coalesce((v_card->>'dsl_original_abilities_disabled')::boolean,false)
        AND public.private_card_effect_matches_id_v1(v_card,coalesce(value->'cardIds','[]'::jsonb))
       AND coalesce((value->>'continuous')::boolean,false)=false
       AND (
         coalesce(value->>'activationTiming','')='any'
         OR EXISTS (
           SELECT 1
           FROM public.room_match_states m
           WHERE m.room_id=p_room_id
             AND m.current_turn_user_id=v_user
             AND m.turn_step IN ('begin','file','main')
         )
       )
   LOOP
     IF coalesce((v_def->>'oncePerTurn')::boolean,false) THEN
       v_used:=coalesce(v_card->'dsl_effect_uses','[]'::jsonb);
       IF EXISTS (
         SELECT 1
         FROM jsonb_array_elements(v_used) u(value)
         WHERE u.value->>'effect_id'=v_def->>'effectId'
           AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_turn
       ) THEN
         CONTINUE;
       END IF;
       v_used:=v_used||jsonb_build_array(jsonb_build_object(
         'effect_id',v_def->>'effectId',
         'turn_number',v_turn
       ));
       PERFORM public.private_card_effect_patch_card_v1(
         p_room_id,v_user,v_card->>'instance_id',
         jsonb_build_object('dsl_effect_uses',v_used)
       );
     END IF;

     v_conditions:=coalesce(v_def->'conditions','[]'::jsonb);
     IF public.private_card_effect_conditions_match_v1(
       p_room_id,v_user,v_user,v_card,v_context,'{}'::jsonb,v_conditions
     ) THEN
       v_items:=v_items||jsonb_build_array(jsonb_build_object(
         'source_instance_id',v_card->>'instance_id',
         'source_card_key',v_card->>'key',
         'source_name',public.private_card_effect_name_v1(v_card),
         'effect_id',v_def->>'effectId',
         'label',coalesce(v_def->>'activationLabelKo',v_def->>'effectId','카드 효과'),
         'activation_timing',coalesce(v_def->>'activationTiming','turn'),
         'current_file_count',v_file_count
       ));
     END IF;
   END LOOP;
 END LOOP;

 -- Event-card abilities are synthetic sources rather than field cards.
 v_case_key:=upper(regexp_replace(coalesce(v_board.event_key,''),'[^A-Za-z0-9]','','g'));
 IF v_case_key IN ('B10083P','B10083','1139') THEN
   v_case_id:='1139'; v_case_name:='돌아오지 않는 형사';
 ELSIF v_case_key IN ('B11098','B11098P','1261') OR coalesce(v_board.event_rule_code,'')='conan_vs_kid_1261' THEN
   v_case_id:='1261'; v_case_name:='코난 VS 괴도 키드';
 ELSIF v_case_key IN ('B07077P','B07077','0806') THEN
   v_case_id:='0806'; v_case_name:='흔들리는 마음';
 ELSIF v_case_key IN ('B09107P','B09107','1046') OR coalesce(v_board.event_rule_code,'')='culprits_1046' THEN
   v_case_id:='1046'; v_case_name:='범인들의 범행';
 ELSIF v_case_key IN ('B06043P','B06043','0666') THEN
   v_case_id:='0666'; v_case_name:='사랑과 추리의 검도 대회';
 ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_board.event_rule_code,'')='police_academy_1164' THEN
   v_case_id:='1164'; v_case_name:='경찰학교의 목욕탕 청소';
 ELSE
   v_case_id:=NULL;
 END IF;
 IF v_case_id IS NOT NULL AND EXISTS(SELECT 1 FROM public.room_match_states m WHERE m.room_id=p_room_id AND m.current_turn_user_id=v_user AND m.turn_step='main' AND m.pending_action IS NULL) THEN
   v_case_card:=jsonb_build_object(
     'instance_id','case:'||v_board.event_key,'key',v_board.event_key,
     'card_id',v_case_id,'card_num',v_board.event_key,'database_id',v_board.event_key,
     'card_type','event','type','event','name',v_case_name
   );
   FOR v_def IN SELECT value FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb))
     WHERE value->'trigger'->>'event'='case.activated_ability'
       AND public.private_card_effect_matches_id_v1(v_case_card,coalesce(value->'cardIds','[]'::jsonb))
       AND coalesce((value->>'continuous')::boolean,false)=false
       AND (coalesce(value->>'activationTiming','')='any' OR EXISTS(
         SELECT 1 FROM public.room_match_states m WHERE m.room_id=p_room_id
          AND m.current_turn_user_id=v_user AND m.turn_step IN ('begin','file','main')
       ))
   LOOP
     IF coalesce((v_def->>'oncePerTurn')::boolean,false)
        AND coalesce(v_board.case_effect_uses->>(v_def->>'effectId'),'')=v_turn::text THEN
       CONTINUE;
     END IF;
     IF public.private_card_effect_conditions_match_v1(
       p_room_id,v_user,v_user,v_case_card,v_context,'{}'::jsonb,coalesce(v_def->'conditions','[]'::jsonb)
     ) THEN
       v_items:=v_items||jsonb_build_array(jsonb_build_object(
         'source_instance_id',v_case_card->>'instance_id','source_card_key',v_board.event_key,
         'source_name',v_case_name,'effect_id',v_def->>'effectId',
         'label',coalesce(v_def->>'activationLabelKo',v_def->>'effectId'),'activation_timing',coalesce(v_def->>'activationTiming','turn'),
         'current_file_count',v_file_count,'required_file_count',NULL,
         'required_case_phase',v_board.case_phase
       ));
     END IF;
   END LOOP;
 END IF;

 RETURN jsonb_build_object(
   'activations',v_items,
   'locked_activations',v_locked,
   'current_file_count',v_file_count,
   'case_phase',v_board.case_phase
 );
END
$function$
;

CREATE OR REPLACE FUNCTION public.private_card_effect_prepare_miyano_cutin_v1(p_room_id uuid, p_user uuid, p_payload jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
  v_match public.room_match_states%rowtype;
  v_game public.room_player_game_states%rowtype;
  v_card jsonb;
  v_cost_card jsonb;
  v_hand jsonb;
  v_new_hand jsonb;
  v_instance text:=nullif(p_payload->>'instance_id','');
  v_cost_instance text:=nullif(p_payload->>'cost_instance_id','');
  v_card_code text;
  v_partner_color text;
  v_hand_count integer;
  v_bonus integer:=0;
  v_ap numeric;
  v_printed_cut_in text;
  v_ap_match text[];
  v_field_count integer:=0;
  v_event_non_blue boolean;
  v_draw_one boolean:=false;
BEGIN
  SELECT * INTO v_match FROM public.room_match_states WHERE room_id=p_room_id FOR UPDATE;
  SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=p_user FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION '컷인 사용자의 손패를 찾을 수 없습니다.'; END IF;
  v_hand:=coalesce(v_game.hand,'[]'::jsonb);
  SELECT e.value INTO v_card FROM jsonb_array_elements(v_hand) e(value)
    WHERE e.value->>'instance_id'=v_instance LIMIT 1;
  IF v_card IS NULL THEN RAISE EXCEPTION '손패에서 컷인 카드를 찾을 수 없습니다.'; END IF;

  IF public.private_card_effect_matches_id_v1(v_card,'["1117"]'::jsonb) THEN
    v_card_code:=upper(coalesce(v_card->>'key',v_card->>'card_num',v_card->>'cardNum',v_card->>'cardNumber',
      v_card#>>'{sourceData,card_num}',v_card#>>'{sourceData,cardNumber}',''));
    v_partner_color:=public.private_card_effect_partner_color_v1(p_room_id,p_user);
    v_hand_count:=jsonb_array_length(v_hand);
    IF v_card_code='B10058' THEN v_hand_count:=greatest(0,v_hand_count-1); END IF;
    IF v_partner_color='red' THEN v_bonus:=CASE WHEN v_hand_count<=2 THEN 3000 ELSE 1000 END; END IF;
    SELECT coalesce(jsonb_agg(CASE WHEN e.value->>'instance_id'=v_instance
      THEN e.value||jsonb_build_object('cut_in_bonus',v_bonus) ELSE e.value END ORDER BY e.ordinality),'[]'::jsonb)
      INTO v_new_hand FROM jsonb_array_elements(v_hand) WITH ORDINALITY e(value,ordinality);
    UPDATE public.room_player_game_states SET hand=v_new_hand,updated_at=now()
      WHERE room_id=p_room_id AND user_id=p_user;

  ELSIF public.private_card_effect_matches_id_v1(v_card,'["0893"]'::jsonb) THEN
    IF v_match.current_turn_user_id=p_user AND v_cost_instance IS NOT NULL THEN
      SELECT e.value INTO v_cost_card FROM jsonb_array_elements(v_hand) e(value)
        WHERE e.value->>'instance_id'=v_cost_instance AND e.value->>'instance_id'<>v_instance LIMIT 1;
      IF v_cost_card IS NULL OR NOT public.private_card_effect_is_character_v1(v_cost_card) THEN
        RAISE EXCEPTION '미야노 히데미 컷인 비용은 컷인 카드 이외의 손패 캐릭터 1장이어야 합니다.';
      END IF;
      v_ap:=coalesce(nullif(v_cost_card->>'ap','')::numeric,nullif(v_cost_card#>>'{sourceData,ap}','')::numeric,0)
        +coalesce(nullif(v_cost_card->>'ap_bonus','')::numeric,0);
      IF v_ap<1000 THEN RAISE EXCEPTION '미야노 히데미 컷인 비용 캐릭터의 AP가 1000 미만입니다.'; END IF;
      v_bonus:=floor(v_ap/1000)::integer*1000;
      SELECT coalesce(jsonb_agg(e.value ORDER BY e.ordinality) FILTER(WHERE e.value->>'instance_id'<>v_cost_instance),'[]'::jsonb)
        INTO v_new_hand FROM jsonb_array_elements(v_hand) WITH ORDINALITY e(value,ordinality);
      UPDATE public.room_player_game_states SET hand=v_new_hand,
        remove_cards=coalesce(remove_cards,'[]'::jsonb)||jsonb_build_array(v_cost_card),updated_at=now()
        WHERE room_id=p_room_id AND user_id=p_user;
      UPDATE public.room_player_turn_boards SET remove_count=remove_count+1,updated_at=now()
        WHERE room_id=p_room_id AND user_id=p_user;
    END IF;
    SELECT coalesce(jsonb_agg(CASE WHEN e.value->>'instance_id'=v_instance
      THEN e.value||jsonb_build_object('cut_in_bonus',v_bonus) ELSE e.value END ORDER BY e.ordinality),'[]'::jsonb)
      INTO v_new_hand FROM jsonb_array_elements(coalesce(
        (SELECT hand FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=p_user),'[]'::jsonb
      )) WITH ORDINALITY e(value,ordinality);
    UPDATE public.room_player_game_states SET hand=v_new_hand,updated_at=now()
      WHERE room_id=p_room_id AND user_id=p_user;

  ELSIF public.private_card_effect_matches_id_v1(v_card,'["0516"]'::jsonb) THEN
    v_partner_color:=public.private_card_effect_partner_color_v1(p_room_id,p_user);
    IF v_partner_color<>'blue' THEN RAISE EXCEPTION '에도가와 코난 컷인은 청색 파트너일 때만 사용할 수 있습니다.'; END IF;
    v_bonus:=1000;
    SELECT event_has_non_blue_color INTO v_event_non_blue FROM public.room_player_decks WHERE room_id=p_room_id AND user_id=p_user;
    v_draw_one:=NOT coalesce(v_event_non_blue,true);
    SELECT coalesce(jsonb_agg(CASE WHEN e.value->>'instance_id'=v_instance
      THEN v_card||jsonb_build_object('cut_in_bonus',v_bonus) ELSE e.value END ORDER BY e.ordinality),'[]'::jsonb)
      INTO v_new_hand FROM jsonb_array_elements(v_hand) WITH ORDINALITY e(value,ordinality);
    UPDATE public.room_player_game_states SET hand=v_new_hand,updated_at=now() WHERE room_id=p_room_id AND user_id=p_user;
    IF v_draw_one THEN PERFORM public.draw_private_turn_card(p_room_id,p_user,'hand'); END IF;

  ELSIF public.private_card_effect_matches_id_v1(v_card,'["0491"]'::jsonb) THEN
    v_bonus:=0;
    IF v_match.current_turn_user_id=p_user THEN
      SELECT count(*)::integer INTO v_field_count
      FROM public.room_player_turn_boards b
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
      WHERE b.room_id=p_room_id AND b.user_id=p_user
        AND public.private_card_effect_is_character_v1(e.value)
        AND public.private_card_effect_has_trait_v1(e.value,'少年探偵団');
      v_bonus:=greatest(coalesce(v_field_count,0),0)*1000;
    END IF;
    SELECT coalesce(jsonb_agg(CASE WHEN e.value->>'instance_id'=v_instance
      THEN v_card||jsonb_build_object('cut_in_bonus',v_bonus) ELSE e.value END ORDER BY e.ordinality),'[]'::jsonb)
      INTO v_new_hand FROM jsonb_array_elements(v_hand) WITH ORDINALITY e(value,ordinality);
    UPDATE public.room_player_game_states SET hand=v_new_hand,updated_at=now() WHERE room_id=p_room_id AND user_id=p_user;

  ELSE
    -- Generic printed-text cut-ins (e.g. D04009 / internal 0140) carry their
    -- AP bonus in sourceData.cut_in rather than a normalized numeric field.
    v_printed_cut_in:=concat_ws(' ',
      v_card->>'cut_in',v_card->>'cutIn',v_card->>'cut_in_text',v_card->>'cutInText',
      v_card->>'cut_in_effect',v_card->>'cutInEffect',
      v_card#>>'{sourceData,cut_in}',v_card#>>'{sourceData,cutIn}',
      v_card#>>'{sourceData,cut_in_text}',v_card#>>'{sourceData,cutInText}',
      v_card#>>'{raw,cut_in}',v_card#>>'{raw,cutIn}'
    );
    v_bonus:=greatest(0,coalesce(nullif(v_card->>'cut_in_bonus','')::integer,0));
    IF v_printed_cut_in ~ '(カットイン|컷인|cut[[:space:]_-]*in)' THEN
      v_ap_match:=regexp_match(v_printed_cut_in,'(ＡＰ|AP)[[:space:]]*[＋+][[:space:]]*([0-9０-９,，]+)');
      IF v_ap_match IS NOT NULL THEN
        v_bonus:=greatest(v_bonus,
          replace(translate(v_ap_match[2],'０１２３４５６７８９，','0123456789,'),',','')::integer
        );
      END IF;
    END IF;
    IF v_bonus>0 THEN
      SELECT coalesce(jsonb_agg(CASE WHEN e.value->>'instance_id'=v_instance
        THEN e.value||jsonb_build_object('cut_in_bonus',v_bonus) ELSE e.value END ORDER BY e.ordinality),'[]'::jsonb)
        INTO v_new_hand FROM jsonb_array_elements(v_hand) WITH ORDINALITY e(value,ordinality);
      UPDATE public.room_player_game_states SET hand=v_new_hand,updated_at=now()
        WHERE room_id=p_room_id AND user_id=p_user;
    END IF;
  END IF;
END
$function$
;

CREATE OR REPLACE FUNCTION public.perform_private_turn_action_v2_legacy(p_room_id uuid, p_action text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_user uuid := auth.uid();
  v_match record;
  v_board record;
  v_game record;
  v_owner uuid;
  v_card jsonb;
  v_file_top jsonb;
  v_hand_new jsonb;
  v_files_new jsonb;
  v_field_new jsonb;
  v_remove_new jsonb;
  v_deck_new jsonb;
  v_id text;
  v_owner_id uuid;
  v_dest text;
  v_count integer;
  v_i integer;
  v_cost numeric;
  v_cost_limit integer;
  v_label text := '';
  v_old_result jsonb;
  v_opponent_board public.room_player_turn_boards%rowtype;
  v_opponent_game public.room_player_game_states%rowtype;
  v_attacker jsonb;
  v_target jsonb;
  v_pending jsonb;
  v_mr_value integer;
  v_bonus integer;
  v_ap numeric;
  v_target_ap numeric;
  v_amount integer;
  v_status text;
  v_is_mr_partner boolean := false;
  v_is_non_mr_partner boolean := false;
  v_partner_non_mr_new jsonb;
  v_new_status_field jsonb;
  v_evidence_cards jsonb;
  v_instance_order jsonb;
  v_ordered_cards jsonb;
  v_shared_ids jsonb;
  v_source_id uuid;
  v_peek public.room_deck_peeks%rowtype;
  v_other_user uuid;
  v_target_user_id uuid;
  v_target_id text;
  v_attack_id text;
  v_allow_fresh boolean;
  v_hand_reveal_ids jsonb;
  v_hand_reveal_cards jsonb;
  v_culprit_count integer := 0;
  v_deck_size integer := 0;
  v_culprit_key text;
  v_kid_stun_lock boolean := false;
  v_cut_in_subject jsonb;
  v_sotam_context jsonb;
begin
  if v_user is null then raise exception '로그인이 필요합니다.'; end if;
  if jsonb_typeof(coalesce(p_payload, '{}'::jsonb)) <> 'object' then raise exception '행동 데이터 형식이 올바르지 않습니다.'; end if;
  select * into v_match from public.room_match_states m where m.room_id = p_room_id for update;
  if not found then raise exception '먼저 게임을 시작해 주세요.'; end if;
  if not exists (select 1 from public.room_players rp where rp.room_id = p_room_id and rp.user_id = v_user) then
    raise exception '이 방의 참가자가 아닙니다.';
  end if;
  if v_match.phase <> 'playing' or v_match.game_over then raise exception '진행 중인 게임이 아닙니다.'; end if;
  if cardinality(coalesce(v_match.cancel_requested_by, '{}'::uuid[])) > 0 then
    raise exception '중도 종료 응답 대기 중입니다. 상대가 응답할 때까지 게임이 일시 중지됩니다.';
  end if;
  select * into v_board from public.room_player_turn_boards b where b.room_id = p_room_id and b.user_id = v_user for update;
  if not found then raise exception '자신의 보드 데이터를 찾을 수 없습니다.'; end if;
  select * into v_game from public.room_player_game_states g where g.room_id = p_room_id and g.user_id = v_user for update;
  if not found then raise exception '자신의 게임 데이터를 찾을 수 없습니다.'; end if;

  if exists (select 1 from public.room_deck_peeks p where p.room_id = p_room_id)
    and p_action not in ('peek_deck','share_deck_peek_card','share_all_deck_peek_cards','take_deck_peek_card','remove_deck_peek_card','return_deck_peek','acknowledge_shared_deck_peek','reveal_hand_cards','acknowledge_hand_reveal') then
    raise exception '덱에서 꺼내 본 카드를 먼저 덱으로 되돌려 주세요.';
  end if;

  if v_match.pending_action is not null and v_match.pending_action ->> 'type' in ('character_contact_guard', 'character_contact', 'mislead_response', 'evidence_attack_reveal', 'evidence_attack', 'deck_remove_reveal', 'file_remove_reveal', 'culprits_crime_reveal', 'evidence_remove_reveal') then
    if p_action not in ('guard_contact_with_character','decline_contact_guard','contact_adjust_ap','contact_use_cutin','contact_pass_cutin','contact_use_disguise','resolve_mislead','pass_mislead','resolve_evidence_attack','guard_with_character','decline_guard','acknowledge_deck_remove','acknowledge_file_remove','acknowledge_hand_reveal','acknowledge_culprits_crime','acknowledge_evidence_remove') then
      raise exception '현재 진행 중인 응답을 먼저 마쳐 주세요.';
    end if;
  elsif p_action in ('guard_contact_with_character','decline_contact_guard','contact_adjust_ap','contact_use_cutin','contact_pass_cutin','contact_use_disguise','resolve_mislead','pass_mislead','resolve_evidence_attack','guard_with_character','decline_guard','acknowledge_deck_remove','acknowledge_file_remove','acknowledge_culprits_crime','acknowledge_evidence_remove') then
    raise exception '응답할 컨택/미스리드/증거 공개가 없습니다.';
  end if;


  IF coalesce(v_match.pending_action->>'type','') IN (
    'opponent_hand_request','opponent_hand_select','opponent_hand_discard_confirmation',
    'opponent_hand_reveal_confirmation'
  ) AND NOT (
    coalesce(v_match.pending_action->>'type','')='opponent_hand_reveal_confirmation'
    AND p_action='acknowledge_hand_reveal'
  ) THEN
    RAISE EXCEPTION '상대 손패 요청/선택/확인을 먼저 완료해 주세요.';
  END IF;

  -- Temporarily reveal only selected cards from the current player's hand; never move them.
  if p_action = 'reveal_hand_cards' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 마친 뒤 손패를 공개해 주세요.'; end if;
    if exists (select 1 from public.room_hand_reveals r where r.room_id=p_room_id) then raise exception '상대가 이전에 공개한 손패를 먼저 확인해 주세요.'; end if;
    v_hand_reveal_ids := p_payload -> 'instance_ids';
    if v_hand_reveal_ids is null or jsonb_typeof(v_hand_reveal_ids) <> 'array'
       or jsonb_array_length(v_hand_reveal_ids) < 1 or jsonb_array_length(v_hand_reveal_ids) > jsonb_array_length(coalesce(v_game.hand,'[]'::jsonb)) then
      raise exception '공개할 손패 카드를 1장 이상 선택해 주세요.';
    end if;
    if (select count(distinct value) from jsonb_array_elements_text(v_hand_reveal_ids)) <> jsonb_array_length(v_hand_reveal_ids) then
      raise exception '공개 카드 선택에 중복 항목이 있습니다.';
    end if;
    select coalesce(jsonb_agg(h.value order by requested.ordinality), '[]'::jsonb)
      into v_hand_reveal_cards
      from jsonb_array_elements_text(v_hand_reveal_ids) with ordinality requested(value, ordinality)
      join jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) h(value)
        on h.value ->> 'instance_id' = requested.value;
    if jsonb_array_length(coalesce(v_hand_reveal_cards,'[]'::jsonb)) <> jsonb_array_length(v_hand_reveal_ids) then
      raise exception '손패에 없는 카드가 포함되어 있습니다. 손패를 새로고침한 후 다시 선택해 주세요.';
    end if;
    select rp.user_id into v_other_user from public.room_players rp
      where rp.room_id=p_room_id and rp.user_id<>v_user limit 1;
    if v_other_user is null then raise exception '공개할 상대 플레이어를 찾을 수 없습니다.'; end if;
    insert into public.room_hand_reveals(room_id,source_user_id,viewer_user_id,cards,created_at)
      values(p_room_id,v_user,v_other_user,v_hand_reveal_cards,now());
    update public.room_match_states m set state_version=state_version+1,
      last_action_label=format('손패 %s장을 상대에게 잠시 공개했습니다.',jsonb_array_length(v_hand_reveal_cards))
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'acknowledge_hand_reveal' then
    delete from public.room_hand_reveals r
      where r.room_id=p_room_id and r.viewer_user_id=v_user;
    if not found then raise exception '확인할 공개 손패가 없습니다.'; end if;
    update public.room_match_states m set
      pending_action=case when m.pending_action->>'type'='opponent_hand_reveal_confirmation' then null else m.pending_action end,
      state_version=state_version+1,
      last_action_label=case when m.pending_action->>'type'='opponent_hand_reveal_confirmation'
        then '상대 손패 공개 확인을 완료했습니다.'
        else '상대가 공개한 손패를 확인했습니다.' end
    where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Temporarily reserve the top N cards of either player's deck for a private peek.
  if p_action = 'peek_deck' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 마친 뒤 덱을 살펴봐 주세요.'; end if;
    if exists (select 1 from public.room_deck_peeks p where p.room_id=p_room_id) then raise exception '현재 덱을 살펴보는 중입니다. 먼저 되돌려 주세요.'; end if;
    v_source_id := coalesce(nullif(p_payload ->> 'source_user_id','')::uuid, v_user);
    if not exists (select 1 from public.room_players rp where rp.room_id=p_room_id and rp.user_id=v_source_id) then raise exception '선택한 덱의 소유자를 찾을 수 없습니다.'; end if;
    v_count := coalesce(nullif(p_payload ->> 'count','')::integer, 1);
    if v_count < 1 or v_count > 100 then raise exception '덱에서 살펴볼 카드는 1~100장으로 지정해 주세요.'; end if;
    select gs.deck_order into v_deck_new from public.room_player_game_states gs where gs.room_id=p_room_id and gs.user_id=v_source_id for update;
    if jsonb_array_length(coalesce(v_deck_new,'[]'::jsonb)) < v_count then raise exception '선택한 덱에 살펴볼 만큼의 카드가 없습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.ordinality <= v_count), '[]'::jsonb),
           coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.ordinality > v_count), '[]'::jsonb)
      into v_files_new, v_hand_new from jsonb_array_elements(v_deck_new) with ordinality e(value, ordinality);
    update public.room_player_game_states gs set deck_order=v_hand_new, updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_source_id;
    insert into public.room_deck_peeks(room_id,source_user_id,viewer_user_id,cards,shared_instance_ids,updated_at)
      values(p_room_id,v_source_id,v_user,v_files_new,'[]'::jsonb,now());
    update public.room_match_states m set state_version=state_version+1,last_action_label=format('덱 위 %s장을 임시로 살펴봅니다. 확인 후 순서를 정해 되돌려 주세요.',v_count) where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'take_deck_peek_card' then
    select * into v_peek from public.room_deck_peeks p
      where p.room_id=p_room_id and p.viewer_user_id=v_user and p.returned_at is null for update;
    if not found or v_peek.source_user_id <> v_user then raise exception '본인 덱을 살펴보는 중일 때만 선택한 카드를 손패로 가져올 수 있습니다.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    if coalesce(v_peek.shared_instance_ids,'[]'::jsonb) @> jsonb_build_array(v_id) then NULL; end if;
    select e.value into v_card from jsonb_array_elements(coalesce(v_peek.cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id;
    if v_card is null then raise exception '살펴보는 카드 목록에서 선택한 카드를 찾지 못했습니다.'; end if;
    update public.room_player_game_states gs set hand=coalesce(gs.hand,'[]'::jsonb)||jsonb_build_array(v_card),updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_user;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id'<>v_id),'[]'::jsonb)
      into v_files_new from jsonb_array_elements(coalesce(v_peek.cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    if jsonb_array_length(coalesce(v_files_new,'[]'::jsonb))=0 then
      delete from public.room_deck_peeks where room_id=p_room_id;
    else
      update public.room_deck_peeks p set cards=v_files_new,shared_instance_ids=coalesce(p.shared_instance_ids,'[]'::jsonb) - v_id,updated_at=now() where p.room_id=p_room_id;
    end if;
    update public.room_match_states m set state_version=state_version+1,last_action_label='살펴본 카드 한 장을 손패로 가져왔습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'remove_deck_peek_card' then
    select * into v_peek from public.room_deck_peeks p
      where p.room_id = p_room_id and p.viewer_user_id = v_user and p.returned_at is null for update;
    if not found then raise exception '현재 본인에게 열린 덱 살펴보기 창이 없습니다.'; end if;
    if v_peek.source_user_id is distinct from v_user then
      raise exception '본인 덱을 살펴보는 중일 때만 선택한 카드를 리무브할 수 있습니다.';
    end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    if v_id is null then raise exception '리무브할 카드를 선택해 주세요.'; end if;
    if coalesce(v_peek.shared_instance_ids,'[]'::jsonb) @> jsonb_build_array(v_id) then
      raise exception '상대에게 공개하도록 지정한 카드는 공개 지정을 취소한 뒤 리무브해 주세요.';
    end if;
    select e.value into v_card from jsonb_array_elements(coalesce(v_peek.cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id' = v_id;
    if v_card is null then raise exception '살펴보는 카드 목록에서 선택한 카드를 찾지 못했습니다.'; end if;

    select coalesce(jsonb_agg(e.value order by e.ordinality)
      filter (where e.value ->> 'instance_id' is distinct from v_id), '[]'::jsonb)
      into v_files_new
      from jsonb_array_elements(coalesce(v_peek.cards,'[]'::jsonb)) with ordinality e(value,ordinality);

    update public.room_player_game_states gs
      set remove_cards = coalesce(gs.remove_cards,'[]'::jsonb)
          || jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving'),
          updated_at = now()
      where gs.room_id = p_room_id and gs.user_id = v_user;
    if not found then raise exception '자신의 게임 데이터를 찾을 수 없습니다.'; end if;

    update public.room_player_turn_boards tb
      set remove_count = coalesce(tb.remove_count,0) + 1, updated_at = now()
      where tb.room_id = p_room_id and tb.user_id = v_user;

    if jsonb_array_length(coalesce(v_files_new,'[]'::jsonb)) = 0
       and jsonb_array_length(coalesce(v_peek.shared_instance_ids,'[]'::jsonb)) = 0 then
      delete from public.room_deck_peeks p where p.room_id = p_room_id;
    else
      update public.room_deck_peeks p set cards = coalesce(v_files_new,'[]'::jsonb), updated_at = now()
        where p.room_id = p_room_id and p.viewer_user_id = v_user and p.returned_at is null;
    end if;

    update public.room_match_states m set state_version = state_version + 1,
      last_action_label = '덱 살펴보기에서 선택한 카드 한 장을 리무브 에이리어로 이동했습니다.'
      where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'share_deck_peek_card' then
    select * into v_peek from public.room_deck_peeks p where p.room_id=p_room_id and p.viewer_user_id=v_user and p.returned_at is null for update;
    if not found then raise exception '현재 본인에게 열린 덱 살펴보기 창이 없습니다.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    if not exists (select 1 from jsonb_array_elements(coalesce(v_peek.cards,'[]'::jsonb)) c(value) where c.value ->> 'instance_id'=v_id) then raise exception '공개할 카드를 찾을 수 없습니다.'; end if;
    if coalesce(v_peek.shared_instance_ids,'[]'::jsonb) @> jsonb_build_array(v_id) then
      select coalesce(jsonb_agg(to_jsonb(e.value) order by e.ordinality),'[]'::jsonb) into v_shared_ids
      from jsonb_array_elements_text(coalesce(v_peek.shared_instance_ids,'[]'::jsonb)) with ordinality e(value,ordinality) where e.value <> v_id;
    else
      v_shared_ids := coalesce(v_peek.shared_instance_ids,'[]'::jsonb) || jsonb_build_array(v_id);
    end if;
    update public.room_deck_peeks p set shared_instance_ids=v_shared_ids, shared_acknowledged=false, updated_at=now() where p.room_id=p_room_id;
    update public.room_match_states m set state_version=state_version+1,last_action_label=case when coalesce(v_peek.shared_instance_ids,'[]'::jsonb) @> jsonb_build_array(v_id) then '덱 살펴보기에서 선택한 카드의 공개 선택을 취소했습니다.' else '덱 살펴보기에서 선택한 카드를 상대에게 공개했습니다.' end where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'share_all_deck_peek_cards' then
    select * into v_peek from public.room_deck_peeks p
      where p.room_id=p_room_id and p.viewer_user_id=v_user and p.returned_at is null for update;
    if not found then raise exception '공개할 본인 덱 살펴보기 창이 없습니다.'; end if;
    if jsonb_array_length(coalesce(v_peek.cards,'[]'::jsonb))=0 then raise exception '공개할 카드가 없습니다.'; end if;
    if jsonb_array_length(coalesce(v_peek.shared_instance_ids,'[]'::jsonb))=jsonb_array_length(coalesce(v_peek.cards,'[]'::jsonb)) then
      v_shared_ids := '[]'::jsonb;
    else
      select coalesce(jsonb_agg(to_jsonb(card.value ->> 'instance_id') order by card.ordinality),'[]'::jsonb)
        into v_shared_ids from jsonb_array_elements(coalesce(v_peek.cards,'[]'::jsonb)) with ordinality card(value,ordinality);
    end if;
    update public.room_deck_peeks p set shared_instance_ids=v_shared_ids,shared_acknowledged=false,updated_at=now() where p.room_id=p_room_id;
    update public.room_match_states m set state_version=state_version+1,last_action_label=case when jsonb_array_length(v_shared_ids)=0 then '덱 전체 공개 선택을 취소했습니다.' else format('덱 %s장을 상대에게 전체 공개하도록 선택했습니다.',jsonb_array_length(v_shared_ids)) end where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'return_deck_peek' then
    select * into v_peek from public.room_deck_peeks p where p.room_id=p_room_id and p.viewer_user_id=v_user and p.returned_at is null for update;
    if not found then raise exception '현재 되돌릴 덱 살펴보기 카드가 없습니다.'; end if;
    v_dest := lower(coalesce(p_payload ->> 'destination','top'));
    if v_dest not in ('top','bottom') then raise exception '덱 되돌리기 위치는 top 또는 bottom이어야 합니다.'; end if;
    v_instance_order := p_payload -> 'instance_order';
    if v_instance_order is null or jsonb_typeof(v_instance_order) <> 'array' or jsonb_array_length(v_instance_order) <> jsonb_array_length(coalesce(v_peek.cards,'[]'::jsonb)) then raise exception '되돌릴 카드의 순서 목록이 올바르지 않습니다.'; end if;
    if (select count(distinct value) from jsonb_array_elements_text(v_instance_order)) <> jsonb_array_length(v_instance_order) then raise exception '카드 순서에 중복된 카드가 있습니다.'; end if;
    select coalesce(jsonb_agg(card.value order by ids.ordinality),'[]'::jsonb)
      into v_ordered_cards
      from jsonb_array_elements_text(v_instance_order) with ordinality ids(value,ordinality)
      join jsonb_array_elements(coalesce(v_peek.cards,'[]'::jsonb)) card(value) on card.value ->> 'instance_id'=ids.value;
    if jsonb_array_length(coalesce(v_ordered_cards,'[]'::jsonb)) <> jsonb_array_length(coalesce(v_peek.cards,'[]'::jsonb)) then raise exception '되돌릴 카드 목록에 현재 살펴본 카드가 아닌 항목이 있습니다.'; end if;
    select gs.deck_order into v_deck_new from public.room_player_game_states gs where gs.room_id=p_room_id and gs.user_id=v_peek.source_user_id for update;
    if v_dest='top' then v_deck_new := coalesce(v_ordered_cards,'[]'::jsonb) || coalesce(v_deck_new,'[]'::jsonb);
    else v_deck_new := coalesce(v_deck_new,'[]'::jsonb) || coalesce(v_ordered_cards,'[]'::jsonb); end if;
    update public.room_player_game_states gs set deck_order=v_deck_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_peek.source_user_id;
    if jsonb_array_length(coalesce(v_peek.shared_instance_ids,'[]'::jsonb)) > 0 and not coalesce(v_peek.shared_acknowledged,false) then
      update public.room_deck_peeks p set returned_at=now(),updated_at=now() where p.room_id=p_room_id;
    else
      delete from public.room_deck_peeks p where p.room_id=p_room_id;
    end if;
    update public.room_match_states m set state_version=state_version+1,last_action_label=format('살펴본 %s장을 순서를 지정해 덱 %s에 되돌렸습니다.%s',jsonb_array_length(v_ordered_cards),case when v_dest='top' then '위' else '아래' end,case when jsonb_array_length(coalesce(v_peek.shared_instance_ids,'[]'::jsonb)) > 0 then ' 상대가 공개 카드를 확인할 때까지 대기합니다.' else '' end) where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'acknowledge_shared_deck_peek' then
    select * into v_peek from public.room_deck_peeks p
    where p.room_id=p_room_id and p.viewer_user_id <> v_user
      and jsonb_array_length(coalesce(p.shared_instance_ids,'[]'::jsonb)) > 0
      and not coalesce(p.shared_acknowledged,false)
    for update;
    if not found then raise exception '확인할 공개 덱 카드가 없습니다.'; end if;
    if v_peek.returned_at is not null then
      delete from public.room_deck_peeks p where p.room_id=p_room_id;
    else
      update public.room_deck_peeks p set shared_acknowledged=true,updated_at=now() where p.room_id=p_room_id;
    end if;
    update public.room_match_states m set state_version=state_version+1,last_action_label='상대가 공개한 덱 카드를 확인했습니다. 공개 창을 닫았습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Reserve the first N deck cards and reveal them to both players. Only after both acknowledge
  -- the reveal are the cards moved from the deck to the owner's remove area.
  if p_action = 'remove_top_deck' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답이나 공개 확인을 먼저 완료해 주세요.'; end if;
    v_count := coalesce(nullif(p_payload ->> 'count','')::integer,1);
    select gs.deck_order into v_deck_new from public.room_player_game_states gs
      where gs.room_id=p_room_id and gs.user_id=v_user for update;
    if v_count < 1 or v_count > jsonb_array_length(coalesce(v_deck_new,'[]'::jsonb)) then raise exception '리무브할 장수가 현재 덱의 카드 수를 벗어났습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.ordinality<=v_count),'[]'::jsonb)
      into v_files_new from jsonb_array_elements(coalesce(v_deck_new,'[]'::jsonb)) with ordinality e(value,ordinality);
    if jsonb_array_length(coalesce(v_files_new,'[]'::jsonb))<>v_count then raise exception '덱 위 카드 목록을 준비하지 못했습니다.'; end if;
    v_pending := jsonb_build_object(
      'type','deck_remove_reveal',
      'source_user_id',v_user::text,
      'cards',v_files_new,
      'acknowledged_user_ids','[]'::jsonb,
      'requested_count',v_count
    );
    update public.room_match_states m set pending_action=v_pending,state_version=state_version+1,
      last_action_label=format('덱 위 %s장을 양쪽 플레이어에게 공개했습니다. 두 사람 모두 확인하면 리무브로 이동합니다.',v_count)
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'acknowledge_deck_remove' then
    if v_match.pending_action ->> 'type' is distinct from 'deck_remove_reveal' then raise exception '확인할 덱 리무브 공개가 없습니다.'; end if;
    v_shared_ids := coalesce(v_match.pending_action -> 'acknowledged_user_ids','[]'::jsonb);
    if v_shared_ids @> jsonb_build_array(v_user::text) then raise exception '이미 공개 확인을 완료했습니다.'; end if;
    v_shared_ids := v_shared_ids || jsonb_build_array(v_user::text);
    v_pending := v_match.pending_action || jsonb_build_object('acknowledged_user_ids',v_shared_ids);
    if jsonb_array_length(v_shared_ids) >= (select count(*) from public.room_players rp where rp.room_id=p_room_id) then
      v_source_id := (v_match.pending_action ->> 'source_user_id')::uuid;
      v_files_new := coalesce(v_match.pending_action -> 'cards','[]'::jsonb);
      v_count := jsonb_array_length(v_files_new);
      if v_count < 1 then raise exception '리무브할 공개 카드가 없습니다.'; end if;
      select gs.deck_order into v_deck_new from public.room_player_game_states gs
        where gs.room_id=p_room_id and gs.user_id=v_source_id for update;
      if jsonb_array_length(coalesce(v_deck_new,'[]'::jsonb)) < v_count then raise exception '공개 확인 중 덱 상태가 바뀌었습니다. 새로고침 후 확인해 주세요.'; end if;
      -- The global pending-action lock prevents deck changes, so dropping the first N preserves the rest.
      select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.ordinality>v_count),'[]'::jsonb)
        into v_hand_new from jsonb_array_elements(coalesce(v_deck_new,'[]'::jsonb)) with ordinality e(value,ordinality);
      update public.room_player_game_states gs set deck_order=coalesce(v_hand_new,'[]'::jsonb),
        remove_cards=coalesce(gs.remove_cards,'[]'::jsonb)||coalesce((
          select jsonb_agg(card.value - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving' order by card.ordinality)
          from jsonb_array_elements(v_files_new) with ordinality card(value,ordinality)
        ),'[]'::jsonb),updated_at=now()
        where gs.room_id=p_room_id and gs.user_id=v_source_id;
      update public.room_player_turn_boards tb set remove_count=remove_count+v_count,updated_at=now()
        where tb.room_id=p_room_id and tb.user_id=v_source_id;
      update public.room_match_states m set pending_action=null,state_version=state_version+1,
        last_action_label=format('양쪽 플레이어가 확인하여 덱 위 %s장을 리무브 에이리어로 이동했습니다.',v_count)
        where m.room_id=p_room_id;
    else
      update public.room_match_states m set pending_action=v_pending,state_version=state_version+1,
        last_action_label=format('덱 위 공개 카드 확인 %s/%s명 완료. 두 사람 모두 확인하면 리무브로 이동합니다.',jsonb_array_length(v_shared_ids),(select count(*) from public.room_players rp where rp.room_id=p_room_id))
        where m.room_id=p_room_id;
    end if;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'acknowledge_file_remove' then
    if v_match.pending_action ->> 'type' is distinct from 'file_remove_reveal' then
      raise exception '확인할 파일 카드 리무브 공개가 없습니다.';
    end if;
    v_shared_ids := coalesce(v_match.pending_action -> 'acknowledged_user_ids','[]'::jsonb);
    if v_shared_ids @> jsonb_build_array(v_user::text) then raise exception '이미 공개 확인을 완료했습니다.'; end if;
    v_shared_ids := v_shared_ids || jsonb_build_array(v_user::text);
    v_pending := v_match.pending_action || jsonb_build_object('acknowledged_user_ids',v_shared_ids);
    if jsonb_array_length(v_shared_ids) >= (select count(*) from public.room_players rp where rp.room_id=p_room_id) then
      v_source_id := (v_match.pending_action ->> 'source_user_id')::uuid;
      v_files_new := coalesce(v_match.pending_action -> 'cards','[]'::jsonb);
      if jsonb_array_length(v_files_new) <> 1 then raise exception '리무브할 파일 카드 정보가 올바르지 않습니다.'; end if;
      select gs.file_cards into v_deck_new from public.room_player_game_states gs
        where gs.room_id=p_room_id and gs.user_id=v_source_id for update;
      v_count := jsonb_array_length(coalesce(v_deck_new,'[]'::jsonb));
      if v_count < 1 then raise exception '확인 중 파일 카드가 사라졌습니다. 상태를 새로고침해 주세요.'; end if;
      v_card := v_deck_new -> (v_count - 1);
      if (v_card ->> 'instance_id') is distinct from (v_files_new -> 0 ->> 'instance_id') then
        raise exception '파일 카드 순서가 바뀌었습니다. 새로고침 후 다시 확인해 주세요.';
      end if;
      select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.ordinality < v_count),'[]'::jsonb)
        into v_hand_new from jsonb_array_elements(coalesce(v_deck_new,'[]'::jsonb)) with ordinality e(value,ordinality);
      update public.room_player_game_states gs set
        file_cards=coalesce(v_hand_new,'[]'::jsonb),
        remove_cards=coalesce(gs.remove_cards,'[]'::jsonb)||jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving'),
        updated_at=now()
        where gs.room_id=p_room_id and gs.user_id=v_source_id;
      update public.room_player_turn_boards tb set
        file_count=greatest(0,coalesce(tb.file_count,0)-1),
        remove_count=coalesce(tb.remove_count,0)+1,
        updated_at=now()
        where tb.room_id=p_room_id and tb.user_id=v_source_id;
      update public.room_match_states m set pending_action=null,state_version=state_version+1,
        last_action_label='양쪽 플레이어가 확인하여 파일 맨 위 카드를 리무브 에이리어로 이동했습니다.'
        where m.room_id=p_room_id;
    else
      update public.room_match_states m set pending_action=v_pending,state_version=state_version+1,
        last_action_label=format('파일 맨 위 카드 리무브 확인 %s/%s명 완료. 두 사람 모두 확인하면 이동합니다.',jsonb_array_length(v_shared_ids),(select count(*) from public.room_players rp where rp.room_id=p_room_id))
        where m.room_id=p_room_id;
    end if;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Reveal only the newest N evidence cards. Revealed cards stay in the evidence pile.
  if p_action = 'expose_evidence' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 마친 뒤 증거를 공개해 주세요.'; end if;
    v_source_id := coalesce(nullif(p_payload ->> 'target_user_id','')::uuid,v_user);
    if not exists (select 1 from public.room_players rp where rp.room_id=p_room_id and rp.user_id=v_source_id) then raise exception '증거 소유자를 찾을 수 없습니다.'; end if;
    v_count := coalesce(nullif(p_payload ->> 'count','')::integer,1);
    select gs.evidence_cards into v_evidence_cards from public.room_player_game_states gs where gs.room_id=p_room_id and gs.user_id=v_source_id for update;
    if v_count < 1 or v_count > jsonb_array_length(coalesce(v_evidence_cards,'[]'::jsonb)) then raise exception '공개할 증거 수가 현재 증거 카드 수를 벗어났습니다.'; end if;
    select coalesce(jsonb_agg(case when e.ordinality > jsonb_array_length(coalesce(v_evidence_cards,'[]'::jsonb))-v_count then e.value || jsonb_build_object('face_up',true) else e.value end order by e.ordinality),'[]'::jsonb)
      into v_evidence_cards from jsonb_array_elements(coalesce(v_evidence_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs set evidence_cards=v_evidence_cards,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_source_id;
    update public.room_match_states m set state_version=state_version+1,last_action_label=format('%s의 가장 위 증거 %s장을 공개했습니다.',case when v_source_id=v_user then '내' else '상대' end,v_count) where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- A successful unguarded evidence attack first publishes the targeted card in a modal.
  if p_action = 'decline_guard' then
    if v_match.pending_action ->> 'type' is distinct from 'evidence_attack' or v_match.pending_action ->> 'target_user_id' is distinct from v_user::text then raise exception '현재 이 공격에 응답할 수 없습니다.'; end if;
    IF EXISTS(
      SELECT 1 FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) g(value)
      WHERE public.private_card_effect_is_character_v1(g.value)
        AND public.private_card_effect_is_active_v1(g.value)
        AND public.private_card_effect_has_keyword_v1(g.value,'must_guard')
    ) THEN
      RAISE EXCEPTION '가드할 수 있는 강제 가드 캐릭터가 있으므로 가드를 거절할 수 없습니다.';
    END IF;
    if jsonb_array_length(coalesce(v_game.evidence_cards,'[]'::jsonb))=0 then raise exception '공개할 증거 카드를 찾을 수 없습니다.'; end if;
    v_card := (v_game.evidence_cards -> (jsonb_array_length(v_game.evidence_cards)-1)) || jsonb_build_object('hirameki_achieved',true);
    v_pending := v_match.pending_action || jsonb_build_object('type','evidence_attack_reveal','revealed_evidence_card',v_card);
    update public.room_match_states m set pending_action=v_pending,state_version=state_version+1,last_action_label=format('증거 공격이 통과했습니다. 대상 증거 %s를 양쪽 플레이어에게 공개했습니다. 확인 후 리무브합니다.',coalesce(v_card ->> 'key','카드')) where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'resolve_evidence_attack' then
    if v_match.pending_action ->> 'type' is distinct from 'evidence_attack_reveal' or v_match.pending_action ->> 'target_user_id' is distinct from v_user::text then raise exception '공개된 증거 공격의 대상 플레이어만 확정할 수 있습니다.'; end if;
    v_source_id := v_user;
    v_card := v_match.pending_action -> 'revealed_evidence_card';
    if v_card is null or jsonb_array_length(coalesce(v_game.evidence_cards,'[]'::jsonb))=0 then raise exception '공개 후 이동할 증거를 찾을 수 없습니다.'; end if;
    v_target := v_game.evidence_cards -> (jsonb_array_length(v_game.evidence_cards)-1);
    if (v_target ->> 'instance_id') is distinct from (v_card ->> 'instance_id') then raise exception '공개 중 증거 순서가 바뀌었습니다. 상태를 새로고침해 주세요.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.ordinality < jsonb_array_length(coalesce(v_game.evidence_cards,'[]'::jsonb))),'[]'::jsonb)
      into v_files_new from jsonb_array_elements(coalesce(v_game.evidence_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs set evidence_cards=v_files_new,remove_cards=coalesce(gs.remove_cards,'[]'::jsonb)||jsonb_build_array(v_card || jsonb_build_object('face_up',true)),updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_source_id;
    update public.room_player_turn_boards b set evidence_count=greatest(0,b.evidence_count-1),remove_count=remove_count+1,updated_at=now() where b.room_id=p_room_id and b.user_id=v_source_id;
    v_source_id := (v_match.pending_action ->> 'attacker_user_id')::uuid;
    IF public.private_card_effect_matches_id_v1(v_card,jsonb_build_array('0375')) THEN
      -- ID:0375's Hirameki replaces the normal successful-evidence-attack reward.
      -- The attacked evidence is already moved to Remove Area above; the attacker
      -- must not draw a replacement evidence card in this specific case.
      update public.room_match_states m set pending_action=null,state_version=state_version+1,
        last_action_label=format('ID:0375 히라메키 발동: 공개된 증거 %s를 리무브했습니다. 공격자는 증거를 획득하지 않습니다.',coalesce(v_card ->> 'key','카드'))
      where m.room_id=p_room_id;
    ELSE
      perform public.draw_private_turn_card(p_room_id,v_source_id,'evidence');
      update public.room_match_states m set pending_action=null,state_version=state_version+1,
        last_action_label=format('공개된 증거 %s를 리무브로 이동했고 공격자가 증거 1장을 얻었습니다.',coalesce(v_card ->> 'key','카드'))
      where m.room_id=p_room_id;
    END IF;
    return public.get_private_turn_state_v2(p_room_id);
  end if;


  if p_action = 'declare_solution' then
    if v_match.current_turn_user_id <> v_user or v_match.turn_step <> 'main' or v_match.pending_action is not null then raise exception '자신의 메인 단계에서만 해결편으로 전환할 수 있습니다.'; end if;
    if v_board.case_phase <> 'incident' then raise exception '이미 해결편입니다.'; end if;
    v_count := case when v_match.first_player_user_id=v_user then 7 else 6 end;
    if v_board.file_count < v_count then raise exception '해결편 전환에는 파일 %장이 필요합니다. 현재 %장입니다.',v_count,v_board.file_count; end if;
    if v_board.partner_rested or v_board.partner_assist_used then raise exception '해결편 전환에는 아직 액티브인 파트너의 어시스트가 필요합니다.'; end if;
    if v_board.next_hint_used then raise exception '넥스트 힌트를 사용한 턴에는 파트너 어시스트 및 해결편 전환을 할 수 없습니다.'; end if;
    update public.room_player_turn_boards b set partner_rested=true,partner_assist_used=true,base_action_done=true,updated_at=now() where b.room_id=p_room_id and b.user_id=v_user;
    update public.room_player_turn_boards b set case_phase='solution',updated_at=now() where b.room_id=p_room_id and b.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,last_action_label='파트너를 어시스트하고 내 보드를 해결편으로 전환했습니다. 파트너는 슬립 상태이므로 사건 해결 선언은 다시 액티브가 된 뒤 가능합니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'begin_turn' then
    if v_match.current_turn_user_id <> v_user or v_match.turn_step <> 'begin' or v_match.pending_action is not null then
      raise exception '현재 턴 시작 단계가 아닙니다.';
    end if;
    select exists (
      select 1
      from public.room_player_turn_boards opponent
      cross join lateral jsonb_array_elements(coalesce(opponent.field_cards, '[]'::jsonb)) other_card(value)
      where opponent.room_id = p_room_id
        and opponent.user_id <> v_user
        and exists (
          select 1
          from unnest(array[
            other_card.value ->> 'key',
            other_card.value ->> 'databaseId',
            other_card.value ->> 'database_id',
            other_card.value ->> 'cardId',
            other_card.value ->> 'card_id',
            other_card.value ->> 'cardNum',
            other_card.value ->> 'card_num',
            other_card.value ->> 'id',
            other_card.value ->> 'cardNumber',
            other_card.value ->> 'card_number',
            other_card.value ->> 'databaseID',
            other_card.value ->> 'cardDatabaseId',
            other_card.value ->> 'card_database_id',
            other_card.value #>> '{sourceData,id}',
            other_card.value #>> '{sourceData,databaseId}',
            other_card.value #>> '{sourceData,database_id}',
            other_card.value #>> '{sourceData,cardId}',
            other_card.value #>> '{sourceData,card_id}',
            other_card.value #>> '{sourceData,cardNum}',
            other_card.value #>> '{sourceData,card_num}',
            other_card.value #>> '{source_data,id}',
            other_card.value #>> '{source_data,databaseId}',
            other_card.value #>> '{source_data,database_id}',
            other_card.value #>> '{source_data,cardId}',
            other_card.value #>> '{source_data,card_id}',
            other_card.value #>> '{source_data,cardNum}',
            other_card.value #>> '{source_data,card_num}',
            other_card.value #>> '{raw,id}',
            other_card.value #>> '{raw,databaseId}',
            other_card.value #>> '{raw,database_id}',
            other_card.value #>> '{raw,cardId}',
            other_card.value #>> '{raw,card_id}',
            other_card.value #>> '{raw,cardNum}',
            other_card.value #>> '{raw,card_num}',
            other_card.value #>> '{data,id}',
            other_card.value #>> '{data,databaseId}',
            other_card.value #>> '{data,database_id}'
          ]) candidate(value)
          where upper(btrim(coalesce(candidate.value, ''))) IN ('B03046','B03046P','ID:0301','0301') OR coalesce(nullif(ltrim(btrim(candidate.value), '0'), ''), '0') = '301'
             or coalesce(nullif(ltrim(regexp_replace(upper(btrim(candidate.value)), '^ID\s*:\s*', ''), '0'), ''), '0') = '301'
             or nullif(ltrim(regexp_replace(coalesce(candidate.value,''), '[^0-9]', '', 'g'), '0'), '') = '301'
             or (
               (
                 NOT EXISTS (
                   SELECT 1
                   FROM unnest(ARRAY[
                     other_card.value ->> 'name',
                     other_card.value ->> 'nameKo',
                     other_card.value ->> 'name_ko',
                     other_card.value ->> 'originalName',
                     other_card.value ->> 'original_name',
                     other_card.value ->> 'translatedName',
                     other_card.value ->> 'cardName',
                     other_card.value ->> 'card_name',
                     other_card.value ->> 'title',
                     other_card.value #>> '{sourceData,name}',
                     other_card.value #>> '{sourceData,originalName}'
                   ]) AS kid_names(value)
                   WHERE nullif(trim(kid_names.value),'') IS NOT NULL
                 )
                 OR EXISTS (
                   SELECT 1
                   FROM unnest(ARRAY[
                     other_card.value ->> 'name',
                     other_card.value ->> 'nameKo',
                     other_card.value ->> 'name_ko',
                     other_card.value ->> 'originalName',
                     other_card.value ->> 'original_name',
                     other_card.value ->> 'translatedName',
                     other_card.value ->> 'cardName',
                     other_card.value ->> 'card_name',
                     other_card.value ->> 'title',
                     other_card.value #>> '{sourceData,name}',
                     other_card.value #>> '{sourceData,originalName}'
                   ]) AS kid_names(value)
                   WHERE regexp_replace(lower(coalesce(kid_names.value,'')), '[[:space:]]', '', 'g')
                     IN ('괴도키드','怪盗キッド')
                 )
               )
               AND lower(coalesce(other_card.value ->> 'card_type', other_card.value ->> 'type', 'character'))
                 IN ('character','캐릭터','キャラクター')
               AND upper(coalesce(other_card.value ->> 'rarity', other_card.value ->> 'rarity_code', '')) = 'SR'
               AND coalesce(nullif(other_card.value ->> 'cost','')::numeric, -1) = 8
               AND coalesce(nullif(other_card.value ->> 'ap','')::numeric, -1) = 7000
               AND coalesce(nullif(other_card.value ->> 'lp','')::numeric, -1) = 2
               AND EXISTS (
                 SELECT 1
                 FROM unnest(ARRAY[
                   other_card.value ->> 'color',
                   other_card.value ->> 'originalColor',
                   other_card.value ->> 'original_color',
                   other_card.value ->> 'colorJp',
                   other_card.value ->> 'colorKo'
                 ]) AS kid_colors(value)
                 WHERE upper(trim(coalesce(kid_colors.value,''))) IN ('백','白','白色','WHITE')
               )
               AND upper(concat_ws(' ',
                 other_card.value ->> 'set',
                 other_card.value ->> 'originalSet',
                 other_card.value ->> 'original_set',
                 other_card.value ->> 'product',
                 other_card.value ->> 'package'
               )) LIKE '%CT-P03%'
             )
        )
    ) into v_kid_stun_lock;

    select coalesce(jsonb_agg(
      case when e.value ->> 'status' = 'stunned'
        then case when v_kid_stun_lock
           then e.value || jsonb_build_object('status','stunned','rested',false,'summoned_this_turn',false,'ap_bonus',0)
           else (e.value-'stunned'-'stun'-'is_stunned') || jsonb_build_object('status','rested','rested',true,'summoned_this_turn',false,'ap_bonus',0)
         end
        else e.value || jsonb_build_object('status','active','rested',false,'summoned_this_turn',false,'ap_bonus',0)
      end order by e.ordinality), '[]'::jsonb)
      into v_new_status_field
    from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) with ordinality e(value, ordinality);
    v_count := case when v_match.turn_number = 1 and v_user = v_match.first_player_user_id then 1 else 2 end;
    update public.room_player_turn_boards b set
      field_cards = v_new_status_field,
      partner_rested = false,
      partner_assist_used = false,
      partner_deduction_used = false,
      character_played_this_turn = false,
      base_character_played_this_turn = false,
      next_hint_used = false,
      next_hint_pending = false,
      base_action_done = false,
      base_card_played_this_turn = false,
      files_to_place = v_count,
      files_placed_this_turn = 0,
      updated_at = now()
    where b.room_id = p_room_id and b.user_id = v_user;
    update public.room_match_states m set turn_step = 'file', state_version = state_version + 1,
      last_action_label = format('턴 %s 시작: 슬립 카드는 액티브, 스턴은 상대 현장에 ID:0301 괴도 키드가 있으면 스턴 유지, 없으면 슬립으로 전환됩니다. 손패 1장 드로우 후 파일 %s장을 배치합니다.', v_match.turn_number, v_count)
    where m.room_id = p_room_id;
    perform public.draw_private_turn_card(p_room_id, v_user, 'hand');
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- File placement is its own action. The cards come from the top of the deck, face down.
  if p_action = 'place_files' then
    if v_match.current_turn_user_id <> v_user or v_match.turn_step <> 'file' then raise exception '현재 파일 배치 단계가 아닙니다.'; end if;
    v_count := greatest(0, v_board.files_to_place - v_board.files_placed_this_turn);
    if v_count < 1 then raise exception '필요한 파일을 이미 모두 배치했습니다.'; end if;
    for v_i in 1..v_count loop
      perform public.draw_private_turn_card(p_room_id, v_user, 'file');
    end loop;
    update public.room_player_turn_boards b set
      file_count = file_count + v_count,
      files_placed_this_turn = files_placed_this_turn + v_count,
      updated_at = now()
    where b.room_id = p_room_id and b.user_id = v_user;
    if v_board.files_placed_this_turn + v_count >= v_board.files_to_place then
      update public.room_match_states m set turn_step = 'main' where m.room_id = p_room_id;
      v_label := format('덱 위에서 파일 %s장을 뒤집어 배치했습니다. 메인 행동을 시작할 수 있습니다.', v_count);
    else
      v_label := format('파일 %s장을 배치했습니다.', v_count);
    end if;
    update public.room_match_states m set state_version = state_version + 1, last_action_label = v_label where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Event cards go to the field while their effect is being resolved. The player moves them
  -- to the remove area only after manually confirming that effect resolution is complete.
  if p_action = 'play_event' then
    if v_match.current_turn_user_id <> v_user or v_match.turn_step <> 'main' or v_match.pending_action is not null then
      raise exception '자신의 메인 단계에서만 이벤트를 사용할 수 있습니다.';
    end if;
    v_id := nullif(p_payload ->> 'instance_id', '');
    select e.value into v_card from jsonb_array_elements(v_game.hand) e(value) where e.value ->> 'instance_id' = v_id;
    if v_card is null then raise exception '손패에서 이벤트 카드를 찾을 수 없습니다.'; end if;
    if coalesce(v_card ->> 'card_type', '') <> 'event' then raise exception '이벤트 카드만 사용할 수 있습니다.'; end if;
    if coalesce(v_board.base_card_played_this_turn, false)
       and not coalesce(v_board.next_hint_pending, false) then
      raise exception '이번 턴의 기본 카드 사용을 이미 완료했습니다. 추가 카드는 넥스트 힌트를 사용해 주세요.';
    end if;
    v_cost_limit := v_board.file_count
      + case when v_board.partner_assist_used then 1 else 0 end
      + case when coalesce(v_board.next_hint_pending,false) then 1 else 0 end;
    v_cost := coalesce(nullif(v_card ->> 'cost', '')::numeric, 0);
    if v_cost > v_cost_limit then raise exception '이벤트 레벨가 현재 상한(%)을 초과합니다.', v_cost_limit; end if;
    if jsonb_array_length(coalesce(v_board.field_cards, '[]'::jsonb)) >= 5 then NULL; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id), '[]'::jsonb)
      into v_hand_new from jsonb_array_elements(v_game.hand) with ordinality e(value, ordinality);
    update public.room_player_game_states g set hand = v_hand_new, updated_at = now() where g.room_id = p_room_id and g.user_id = v_user;
    update public.room_player_turn_boards b set field_cards = coalesce(b.field_cards, '[]'::jsonb) || jsonb_build_array(v_card || jsonb_build_object('rested', false, 'ap_bonus', 0, 'resolving', true)), base_action_done = true, base_card_played_this_turn = true, next_hint_pending = false, updated_at = now()
      where b.room_id = p_room_id and b.user_id = v_user;
    v_label := '이벤트를 현장에 놓았습니다. 카드 효과를 처리합니다.';
    update public.room_match_states m set state_version = state_version + 1, last_action_label = v_label where m.room_id = p_room_id;
    perform public.private_card_effect_start_event_v1(p_room_id,v_user,v_card);
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'finish_event' then
    if exists(select 1 from public.private_card_effect_runs_v1 where room_id=p_room_id)
       or (v_match.pending_action is not null and v_match.pending_action->>'type' like 'card_effect_%') then
      raise exception '이벤트 카드 효과 처리가 끝난 뒤 리무브할 수 있습니다.';
    end if;
    v_id := nullif(p_payload ->> 'instance_id', '');
    select e.value into v_card from jsonb_array_elements(v_board.field_cards) e(value) where e.value ->> 'instance_id' = v_id and coalesce(e.value ->> 'card_type', '') = 'event';
    if v_card is null then raise exception '효과 처리를 마칠 이벤트를 현장에서 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id), '[]'::jsonb)
      into v_field_new from jsonb_array_elements(v_board.field_cards) with ordinality e(value, ordinality);
    update public.room_player_turn_boards b set field_cards = v_field_new, remove_count = remove_count + 1, updated_at = now()
      where b.room_id = p_room_id and b.user_id = v_user;
    update public.room_player_game_states g set remove_cards = coalesce(g.remove_cards, '[]'::jsonb) || jsonb_build_array(v_card - 'resolving'), updated_at = now()
      where g.room_id = p_room_id and g.user_id = v_user;
    update public.room_match_states m set state_version = state_version + 1, last_action_label = '이벤트 효과 처리가 끝나 리무브 영역으로 이동했습니다.' where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Manual effect utility: draw a chosen number of cards, even when an effect resolves off-turn.
  if p_action = 'draw_cards' then
    v_count := coalesce(nullif(p_payload ->> 'count', '')::integer, 1);
    if v_count < 1 or v_count > 20 then raise exception '드로우는 한 번에 1~20장으로 지정해 주세요.'; end if;
    for v_i in 1..v_count loop perform public.draw_private_turn_card(p_room_id, v_user, 'hand'); end loop;
    update public.room_match_states m set state_version = state_version + 1, last_action_label = format('효과 처리로 카드 %s장을 손패에 가져왔습니다.', v_count) where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Additional character deployment is a manual-effect action and bypasses both the normal
  -- once-per-turn character count and the ordinary cost ceiling. The five-card field limit remains.
  if p_action = 'extra_play_event' then
    v_id := nullif(p_payload ->> 'instance_id', '');
    select e.value into v_card
      from jsonb_array_elements(coalesce(v_game.hand, '[]'::jsonb)) e(value)
      where e.value ->> 'instance_id' = v_id;
    if v_card is null then raise exception '추가 사용할 이벤트를 손패에서 찾을 수 없습니다.'; end if;
    if coalesce(v_card ->> 'card_type', '') <> 'event' then raise exception '효과로 추가 사용은 이벤트 카드만 가능합니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id), '[]'::jsonb)
      into v_hand_new
      from jsonb_array_elements(coalesce(v_game.hand, '[]'::jsonb)) with ordinality e(value, ordinality);
    update public.room_player_game_states g
      set hand = v_hand_new, updated_at = now()
      where g.room_id = p_room_id and g.user_id = v_user;
    update public.room_player_turn_boards b
      set field_cards = coalesce(b.field_cards, '[]'::jsonb)
            || jsonb_build_array(v_card || jsonb_build_object('rested', false, 'ap_bonus', 0, 'resolving', true)),
          base_action_done = true,
          base_card_played_this_turn = true,
          next_hint_pending = false,
          updated_at = now()
      where b.room_id = p_room_id and b.user_id = v_user;
    update public.room_match_states m
      set state_version = state_version + 1,
          last_action_label = '효과 처리로 이벤트를 추가 사용했습니다. 카드 효과를 확인한 뒤 [효과 처리 완료 → 리무브]를 누르세요. (턴당 사용 제한 무시)'
      where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'extra_play_character' then
    v_id := nullif(p_payload ->> 'instance_id', '');
    select e.value into v_card from jsonb_array_elements(v_game.hand) e(value) where e.value ->> 'instance_id' = v_id;
    if v_card is null then raise exception '추가 등장할 캐릭터를 손패에서 찾을 수 없습니다.'; end if;
    if coalesce(v_card ->> 'card_type', '') <> 'character' then raise exception '추가 등장은 캐릭터 카드만 가능합니다.'; end if;
    if jsonb_array_length(coalesce(v_board.field_cards, '[]'::jsonb)) >= 5
      and not (upper(coalesce(v_card ->> 'rarity', '')) IN ('MR','MRP')
        and exists (select 1 from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) e(value) where upper(coalesce(e.value ->> 'rarity', '')) IN ('MR','MRP')))
    then IF (
    SELECT count(*)
    FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) AS field_card(value)
    WHERE upper(coalesce(field_card.value ->> 'card_type','')) = 'CHARACTER'
  ) >= 5 THEN
    RAISE EXCEPTION '현장 캐릭터 수 제한을 초과했습니다.';
  END IF; end if;
    if upper(coalesce(v_card ->> 'rarity', '')) IN ('MR','MRP') then perform public.clear_private_field_mr_for_deployment(p_room_id, v_user); end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id), '[]'::jsonb)
      into v_hand_new from jsonb_array_elements(v_game.hand) with ordinality e(value, ordinality);
    update public.room_player_game_states g set hand = v_hand_new, updated_at = now() where g.room_id = p_room_id and g.user_id = v_user;
    update public.room_player_turn_boards b set field_cards = coalesce(b.field_cards, '[]'::jsonb) || jsonb_build_array(v_card || jsonb_build_object('rested', false, 'status', 'active', 'summoned_this_turn', true, 'ap_bonus', 0)), base_action_done = true, base_card_played_this_turn = true, next_hint_pending = false, updated_at = now()
      where b.room_id = p_room_id and b.user_id = v_user;
    update public.room_match_states m set state_version = state_version + 1, last_action_label = '효과 처리로 캐릭터를 추가 등장했습니다. (레벨/턴당 등장 제한 무시)' where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Next Hint is legal only AFTER a main action. Each use takes one face-down file into hand,
  -- then deploys one character from the hand; no once-per-turn count is applied to Next Hint itself.
  if p_action = 'next_hint_take_file' then
    if v_match.current_turn_user_id <> v_user or v_match.turn_step <> 'main' or v_match.pending_action is not null then raise exception '자신의 메인 단계에서만 넥스트 힌트를 사용할 수 있습니다.'; end if;
    if not coalesce(v_board.base_card_played_this_turn,false) then raise exception '기본 캐릭터 또는 이벤트 카드를 먼저 사용해야 넥스트 힌트를 사용할 수 있습니다.'; end if;
    if coalesce(v_board.next_hint_pending,false) then raise exception '이미 넥스트 힌트 등장 카드를 선택하고 있습니다.'; end if;
    if jsonb_array_length(coalesce(v_game.file_cards,'[]'::jsonb)) < 1 then raise exception '파일 에이리어에 가져올 카드가 없습니다.'; end if;
    v_file_top := v_game.file_cards -> (jsonb_array_length(v_game.file_cards)-1);
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.ordinality < jsonb_array_length(v_game.file_cards)),'[]'::jsonb)
      into v_files_new from jsonb_array_elements(coalesce(v_game.file_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs set hand=coalesce(gs.hand,'[]'::jsonb)||jsonb_build_array(v_file_top),file_cards=v_files_new,updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_player_turn_boards b set file_count=greatest(0,b.file_count-1),next_hint_used=true,next_hint_pending=true,updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,last_action_label='넥스트 힌트 선언: 파일 맨 위 카드를 먼저 손패로 가져왔습니다. 이제 손패에서 등장할 캐릭터를 선택하세요.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'next_hint' then
    if v_match.current_turn_user_id <> v_user or v_match.turn_step <> 'main' or v_match.pending_action is not null then raise exception '자신의 메인 단계에서만 넥스트 힌트를 사용할 수 있습니다.'; end if;
    if not coalesce(v_board.base_card_played_this_turn,false) or not coalesce(v_board.next_hint_pending,false) then raise exception '기본 카드를 사용한 뒤 넥스트 힌트를 선언하고 파일 카드를 손패로 가져와야 합니다.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    select e.value into v_card from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id;
    if v_card is null or coalesce(v_card ->> 'card_type','') <> 'character' then raise exception '넥스트 힌트 등장은 손패의 캐릭터 카드만 선택할 수 있습니다.'; end if;
    if jsonb_array_length(coalesce(v_board.field_cards,'[]'::jsonb)) >= 5
      and not (upper(coalesce(v_card ->> 'rarity',''))='MR' and exists(select 1 from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value) where upper(coalesce(e.value ->> 'rarity',''))='MR'))
      then IF (
    SELECT count(*)
    FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) AS field_card(value)
    WHERE upper(coalesce(field_card.value ->> 'card_type','')) = 'CHARACTER'
  ) >= 5 THEN
    RAISE EXCEPTION '현장 캐릭터 수 제한을 초과했습니다.';
  END IF; end if;
    v_cost_limit := v_board.file_count + 1 + case when v_board.partner_assist_used then 1 else 0 end;
    v_cost := coalesce(nullif(v_card ->> 'cost','')::numeric,0);
    if v_cost > v_cost_limit then raise exception '넥스트 힌트 선언 시점의 레벨 상한(%)을 초과합니다.',v_cost_limit; end if;
    if upper(coalesce(v_card ->> 'rarity',''))='MR' then perform public.clear_private_field_mr_for_deployment(p_room_id,v_user); end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id'<>v_id),'[]'::jsonb)
      into v_hand_new from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs set hand=v_hand_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_player_turn_boards b set
      field_cards=coalesce(b.field_cards,'[]'::jsonb)||jsonb_build_array(v_card||jsonb_build_object('rested',false,'status','active','summoned_this_turn',true,'ap_bonus',0)),
      next_hint_pending=false,next_hint_used=false,base_action_done=true,base_card_played_this_turn=true,updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,last_action_label='넥스트 힌트: 손패에서 선택한 캐릭터를 등장했습니다. 파일이 남아 있다면 다시 넥스트 힌트를 선언할 수 있습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'move_evidence_to_hand' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_owner_id := coalesce(nullif(p_payload ->> 'owner_user_id','')::uuid,v_user);
    if v_owner_id <> v_user then raise exception '자신의 증거만 손패로 가져올 수 있습니다.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    select e.value into v_card
      from jsonb_array_elements(coalesce(v_game.evidence_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id;
    if v_card is null then raise exception '증거 에이리어에서 해당 카드를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id' is distinct from v_id),'[]'::jsonb)
      into v_files_new
      from jsonb_array_elements(coalesce(v_game.evidence_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs
      set evidence_cards=v_files_new,
          hand=coalesce(gs.hand,'[]'::jsonb)||jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving' - 'face_up' - 'host_instance_id' - 'set_owner_user_id'),
          updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_player_turn_boards b set evidence_count=greatest(0,coalesce(b.evidence_count,0)-1),updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,
      last_action_label='증거 카드 1장을 손패로 가져왔습니다.'
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Move an already face-up evidence card to its owner's deck bottom, without regard to whose turn it is.
  if p_action = 'move_evidence_to_deck_bottom' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_owner_id := coalesce(nullif(p_payload ->> 'owner_user_id','')::uuid,v_user);
    v_id := nullif(p_payload ->> 'instance_id','');
    if not exists (select 1 from public.room_players rp where rp.room_id=p_room_id and rp.user_id=v_owner_id) then raise exception '증거 카드 소유자를 찾을 수 없습니다.'; end if;
    select * into v_opponent_game from public.room_player_game_states gs where gs.room_id=p_room_id and gs.user_id=v_owner_id for update;
    if not found then raise exception '증거 카드 소유자의 게임 데이터를 찾을 수 없습니다.'; end if;
    select e.value into v_card
      from jsonb_array_elements(coalesce(v_opponent_game.evidence_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id and (coalesce((e.value ->> 'face_up')::boolean,false) is true or v_owner_id=v_user);
    if v_card is null then raise exception '이동할 수 있는 증거 카드를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id' is distinct from v_id),'[]'::jsonb)
      into v_files_new
      from jsonb_array_elements(coalesce(v_opponent_game.evidence_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs
      set evidence_cards=coalesce(v_files_new,'[]'::jsonb),
          deck_order=coalesce(gs.deck_order,'[]'::jsonb)||jsonb_build_array(v_card - 'face_up' - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving'),
          updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_owner_id;
    update public.room_player_turn_boards tb set evidence_count=greatest(0,coalesce(tb.evidence_count,0)-1),updated_at=now()
      where tb.room_id=p_room_id and tb.user_id=v_owner_id;
    update public.room_match_states m set state_version=state_version+1,
      last_action_label=format('%s의 공개 증거 1장을 해당 플레이어의 덱 맨 아래로 이동했습니다.',case when v_owner_id=v_user then '내' else '상대' end)
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Require both players to inspect an evidence card before it leaves the evidence area.
  if p_action = 'acknowledge_evidence_remove' then
    if v_match.pending_action ->> 'type' is distinct from 'evidence_remove_reveal' then
      raise exception '확인할 증거 리무브 공개가 없습니다.';
    end if;
    v_shared_ids := coalesce(v_match.pending_action -> 'acknowledged_user_ids','[]'::jsonb);
    if v_shared_ids @> jsonb_build_array(v_user::text) then
      raise exception '이미 이 증거 카드를 확인했습니다.';
    end if;
    v_shared_ids := v_shared_ids || jsonb_build_array(v_user::text);

    if jsonb_array_length(v_shared_ids) < 2 then
      update public.room_match_states m
        set pending_action=jsonb_set(v_match.pending_action,'{acknowledged_user_ids}',v_shared_ids,true),
            state_version=state_version+1,
            last_action_label=format('증거 리무브 확인 %s/2명 완료. 두 사람 모두 확인하면 이동합니다.',jsonb_array_length(v_shared_ids))
        where m.room_id=p_room_id;
      return public.get_private_turn_state_v2(p_room_id);
    end if;

    v_owner_id := nullif(v_match.pending_action ->> 'owner_user_id','')::uuid;
    v_card := v_match.pending_action -> 'revealed_evidence_card';
    v_id := nullif(v_card ->> 'instance_id','');
    if v_owner_id is null or v_id is null then
      raise exception '공개된 증거 카드의 소유자 또는 인스턴스 ID가 없습니다.';
    end if;
    select * into v_opponent_game
      from public.room_player_game_states gs
      where gs.room_id=p_room_id and gs.user_id=v_owner_id
      for update;
    if not found then raise exception '증거 카드 소유자의 게임 데이터를 찾을 수 없습니다.'; end if;
    if not exists (
      select 1 from jsonb_array_elements(coalesce(v_opponent_game.evidence_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id
    ) then
      raise exception '공개 중 증거 영역이 바뀌었습니다. 새로고침 후 다시 확인해 주세요.';
    end if;

    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id' is distinct from v_id),'[]'::jsonb)
      into v_files_new
      from jsonb_array_elements(coalesce(v_opponent_game.evidence_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs
      set evidence_cards=coalesce(v_files_new,'[]'::jsonb),
          remove_cards=coalesce(gs.remove_cards,'[]'::jsonb)||jsonb_build_array(
            (v_card - 'face_up' - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving')
            || jsonb_build_object('face_up',true,'hirameki_achieved',true)
          ),
          updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_owner_id;
    update public.room_player_turn_boards tb
      set evidence_count=greatest(0,coalesce(tb.evidence_count,0)-1),
          remove_count=coalesce(tb.remove_count,0)+1,updated_at=now()
      where tb.room_id=p_room_id and tb.user_id=v_owner_id;
    update public.room_match_states m
      set pending_action=null,state_version=state_version+1,
          last_action_label=format('%s의 증거 카드를 양쪽 플레이어가 확인해 리무브로 이동했습니다.',case when v_owner_id=v_user then '내' else '상대' end)
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Start the shared reveal first; the evidence itself stays in its owner’s evidence area until both confirm.
  if p_action = 'move_evidence_to_remove' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_owner_id := coalesce(nullif(p_payload ->> 'owner_user_id','')::uuid,v_user);
    v_id := nullif(p_payload ->> 'instance_id','');
    if not exists (select 1 from public.room_players rp where rp.room_id=p_room_id and rp.user_id=v_owner_id) then raise exception '증거 카드 소유자를 찾을 수 없습니다.'; end if;
    select * into v_opponent_game
      from public.room_player_game_states gs
      where gs.room_id=p_room_id and gs.user_id=v_owner_id
      for update;
    if not found then raise exception '증거 카드 소유자의 게임 데이터를 찾을 수 없습니다.'; end if;
    select e.value into v_card
      from jsonb_array_elements(coalesce(v_opponent_game.evidence_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id
        and (coalesce((e.value ->> 'face_up')::boolean,false) is true or v_owner_id=v_user);
    if v_card is null then raise exception '이동할 수 있는 증거 카드를 찾을 수 없습니다.'; end if;
    v_card := v_card || jsonb_build_object('face_up',true,'hirameki_achieved',true);
    v_pending := jsonb_build_object(
      'type','evidence_remove_reveal',
      'owner_user_id',v_owner_id::text,
      'revealed_evidence_card',v_card,
      'acknowledged_user_ids','[]'::jsonb
    );
    update public.room_match_states m
      set pending_action=v_pending,state_version=state_version+1,
          last_action_label=format('%s의 증거 카드 %s를 양쪽 플레이어에게 공개했습니다. 두 사람 모두 확인하면 리무브로 이동합니다.',case when v_owner_id=v_user then '내' else '상대' end,coalesce(v_card ->> 'key','카드'))
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Move a field card between zones for effects. This is intentionally manual-effect powered,
  -- can be used for either player's field, and changes only the appropriate owner's private zone.
  if p_action = 'move_field_card' then
    v_owner_id := coalesce(nullif(p_payload ->> 'owner_user_id', '')::uuid, v_user);
    v_dest := lower(coalesce(p_payload ->> 'destination', ''));
    v_id := nullif(p_payload ->> 'instance_id', '');
    if v_owner_id <> v_user and not exists (select 1 from public.room_players rp where rp.room_id = p_room_id and rp.user_id = v_owner_id) then raise exception '선택한 카드 소유자를 찾을 수 없습니다.'; end if;
    if v_dest not in ('hand', 'deck', 'remove', 'evidence_top') then raise exception '이동 목적지는 손패/덱/리무브/앞면 증거 중에서 선택해 주세요.'; end if;
    if v_dest='evidence_top' and v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료한 뒤 증거 카드를 이동해 주세요.'; end if;
    select * into v_board from public.room_player_turn_boards b where b.room_id = p_room_id and b.user_id = v_owner_id for update;
    if not found then raise exception '카드 소유자의 보드를 찾을 수 없습니다.'; end if;
    select e.value into v_card from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) e(value) where e.value ->> 'instance_id' = v_id;
    v_is_mr_partner := false;
    v_is_non_mr_partner := false;
    if v_card is null and v_board.partner_mr_card ->> 'instance_id' = v_id then
      v_card := v_board.partner_mr_card;
      v_is_mr_partner := true;
    end if;
    if v_card is null then
      select e.value into v_card from jsonb_array_elements(coalesce(v_board.partner_non_mr_cards, '[]'::jsonb)) e(value) where e.value ->> 'instance_id' = v_id;
      v_is_non_mr_partner := v_card is not null;
    end if;
    if v_card is null then raise exception '현장 또는 MR 파트너 에이리어에서 이동할 카드를 찾을 수 없습니다.'; end if;
    if v_is_mr_partner or v_is_non_mr_partner then
      v_field_new := coalesce(v_board.field_cards, '[]'::jsonb);
    else
      select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id), '[]'::jsonb)
        into v_field_new from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) with ordinality e(value, ordinality);
    end if;
    if v_is_non_mr_partner then
      select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' is distinct from v_id), '[]'::jsonb)
        into v_partner_non_mr_new from jsonb_array_elements(coalesce(v_board.partner_non_mr_cards, '[]'::jsonb)) with ordinality e(value, ordinality);
    else
      v_partner_non_mr_new := coalesce(v_board.partner_non_mr_cards, '[]'::jsonb);
    end if;
    select * into v_game from public.room_player_game_states g where g.room_id = p_room_id and g.user_id = v_owner_id for update;
    if not found then raise exception '카드 소유자의 비공개 게임 데이터를 찾을 수 없습니다.'; end if;
    if v_dest='remove'
   and not v_is_mr_partner
   and not v_is_non_mr_partner
   and upper(coalesce(v_card ->> 'rarity',v_card ->> 'rarity_code',v_card ->> 'rarityCode',v_card #>> '{sourceData,rarity}',v_card #>> '{raw,rarity}',p_payload ->> 'rarity','')) IN ('MR','MRP') then
    -- A field MR sent to Remove actually replaces the MR partner-area card.
    if coalesce(v_board.partner_mr_card ->> 'instance_id','') <> ''
       and v_board.partner_mr_card ->> 'instance_id' is distinct from v_id then
      update public.room_player_game_states g
        set remove_cards=coalesce(g.remove_cards,'[]'::jsonb)||jsonb_build_array(
          v_board.partner_mr_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn'
            - 'resolving' - 'host_instance_id' - 'set_owner_user_id'
        ), updated_at=now()
        where g.room_id=p_room_id and g.user_id=v_owner_id;
      update public.room_player_turn_boards b
        set remove_count=coalesce(remove_count,0)+1,updated_at=now()
        where b.room_id=p_room_id and b.user_id=v_owner_id;
    end if;
    update public.room_player_turn_boards b
      set field_cards=v_field_new,
          partner_mr_card=v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn'
            - 'resolving' - 'face_up' - 'host_instance_id' - 'set_owner_user_id',
          partner_non_mr_cards=coalesce(v_partner_non_mr_new,'[]'::jsonb),
          updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_owner_id;
    update public.room_match_states m
      set state_version=state_version+1,
          last_action_label=format('MR %s가 리무브 대신 MR 파트너 에이리어로 이동했습니다.',coalesce(v_card ->> 'key','카드'))
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;
    if v_dest = 'hand' then
      update public.room_player_game_states g set hand = coalesce(g.hand, '[]'::jsonb) || jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving'), updated_at = now()
      where g.room_id = p_room_id and g.user_id = v_owner_id;
    elsif v_dest = 'deck' then
      update public.room_player_game_states g set deck_order = coalesce(g.deck_order, '[]'::jsonb) || jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving'), updated_at = now()
      where g.room_id = p_room_id and g.user_id = v_owner_id;
    elsif v_dest = 'evidence_top' then
      update public.room_player_game_states g set
        evidence_cards = coalesce(g.evidence_cards, '[]'::jsonb) || jsonb_build_array((v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving') || jsonb_build_object('face_up', true)),
        updated_at = now()
      where g.room_id = p_room_id and g.user_id = v_owner_id;
    else
      update public.room_player_game_states g set remove_cards = coalesce(g.remove_cards, '[]'::jsonb) || jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving'), updated_at = now()
      where g.room_id = p_room_id and g.user_id = v_owner_id;
    end if;
    update public.room_player_turn_boards b set
      field_cards = v_field_new,
      partner_mr_card = case when v_is_mr_partner then null else b.partner_mr_card end,
      partner_non_mr_cards = coalesce(v_partner_non_mr_new, '[]'::jsonb),
      evidence_count = coalesce(evidence_count,0) + case when v_dest = 'evidence_top' then 1 else 0 end,
      remove_count = remove_count + case when v_dest = 'remove' then 1 else 0 end,
      updated_at = now()
    where b.room_id = p_room_id and b.user_id = v_owner_id;
    update public.room_match_states m set state_version = state_version + 1,
      last_action_label = format('카드를 %s 영역으로 이동했습니다.', case v_dest when 'hand' then '손패' when 'deck' then '덱 아래' when 'evidence_top' then '앞면 공개 증거 맨 위' else '리무브' end)
      where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Move one selected card from the remove area to the caller's hand.
  if p_action = 'move_remove_card_to_hand' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    select e.value into v_card from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id;
    if v_card is null then raise exception '리무브 영역에서 해당 카드를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id),'[]'::jsonb)
      into v_remove_new from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs set remove_cards=v_remove_new, hand=coalesce(gs.hand,'[]'::jsonb)||jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving' - 'face_up'), updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_player_turn_boards tb set remove_count=greatest(0,coalesce(tb.remove_count,0)-1),updated_at=now() where tb.room_id=p_room_id and tb.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,last_action_label='리무브 영역의 카드를 손패로 가져왔습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Effect-driven appearance from remove area. Nested SET/stacked cards are not counted as field slots.
  if p_action = 'play_remove_character' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    if jsonb_array_length(coalesce(v_board.field_cards,'[]'::jsonb)) >= 5 then IF (
    SELECT count(*)
    FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) AS field_card(value)
    WHERE upper(coalesce(field_card.value ->> 'card_type','')) = 'CHARACTER'
  ) >= 5 THEN
    RAISE EXCEPTION '현장 캐릭터 수 제한을 초과했습니다.';
  END IF; end if;
    select e.value into v_card from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id;
    if v_card is null then raise exception '리무브 영역에서 해당 카드를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id),'[]'::jsonb) into v_remove_new
      from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    v_field_new := coalesce(v_board.field_cards,'[]'::jsonb) || jsonb_build_array((v_card - 'face_up' - 'resolving' - 'level_bonus') || jsonb_build_object('rested',false,'status','active','ap_bonus',0,'level_bonus',0,'summoned_this_turn',true));
    update public.room_player_game_states gs set remove_cards=v_remove_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_player_turn_boards tb set field_cards=v_field_new,remove_count=greatest(0,coalesce(tb.remove_count,0)-1),base_action_done=true,character_played_this_turn=true,updated_at=now() where tb.room_id=p_room_id and tb.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,last_action_label='효과 처리: 리무브 영역의 캐릭터를 현장에 등장시켰습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- Chosen hand/remove card can be transferred into the MR partner area by manual effect.
  if p_action = 'move_card_to_mr_partner' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_dest := lower(coalesce(p_payload ->> 'source',''));
    v_id := nullif(p_payload ->> 'instance_id','');
    if v_dest='hand' then
      select e.value into v_card from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id;
      if v_card is null then raise exception '손패에서 해당 카드를 찾을 수 없습니다.'; end if;
      select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id),'[]'::jsonb) into v_hand_new
        from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) with ordinality e(value,ordinality);
      update public.room_player_game_states gs set hand=v_hand_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
    elsif v_dest='remove' then
      select e.value into v_card from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id;
      if v_card is null then raise exception '리무브 영역에서 해당 카드를 찾을 수 없습니다.'; end if;
      select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id),'[]'::jsonb) into v_remove_new
        from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
      update public.room_player_game_states gs set remove_cards=v_remove_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
      update public.room_player_turn_boards tb set remove_count=greatest(0,coalesce(tb.remove_count,0)-1),updated_at=now() where tb.room_id=p_room_id and tb.user_id=v_user;
    else raise exception '손패 또는 리무브 영역에서 카드를 선택해 주세요.'; end if;
    v_card := (v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving' - 'face_up') || jsonb_build_object('rested',false,'status','active','ap_bonus',0,'summoned_this_turn',false);
    if upper(coalesce(v_card ->> 'rarity', v_card ->> 'rarity_code', v_card ->> 'rarityCode', v_card ->> 'rarityKo', '')) = 'MR' then
      if v_board.partner_mr_card is not null then raise exception 'MR 파트너 에이리어의 MR 슬롯이 이미 사용 중입니다.'; end if;
      update public.room_player_turn_boards tb set partner_mr_card=v_card,updated_at=now()
        where tb.room_id=p_room_id and tb.user_id=v_user;
    else
      update public.room_player_turn_boards tb set partner_non_mr_cards=coalesce(tb.partner_non_mr_cards,'[]'::jsonb)||jsonb_build_array(v_card),updated_at=now()
        where tb.room_id=p_room_id and tb.user_id=v_user;
    end if;
    update public.room_match_states m set state_version=state_version+1,last_action_label=case when upper(coalesce(v_card ->> 'rarity', v_card ->> 'rarity_code', v_card ->> 'rarityCode', v_card ->> 'rarityKo', ''))='MR' then '선택한 MR 카드를 MR 파트너 에이리어에 이동했습니다.' else '선택한 비MR 카드를 MR 외 카드 박스에 이동했습니다.' end where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- SET: put a selected hand/remove/top-of-deck card underneath a target field host visually.
  if p_action = 'set_card_to_field' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_owner_id := coalesce(nullif(p_payload ->> 'host_owner_user_id','')::uuid,v_user);
    v_id := nullif(p_payload ->> 'host_instance_id','');
    v_dest := lower(coalesce(p_payload ->> 'source',''));
    if not exists(select 1 from public.room_players rp where rp.room_id=p_room_id and rp.user_id=v_owner_id) then raise exception '세트 대상 카드 소유자를 찾을 수 없습니다.'; end if;
    select * into v_opponent_board from public.room_player_turn_boards tb where tb.room_id=p_room_id and tb.user_id=v_owner_id for update;
    if not exists(select 1 from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id) then raise exception '세트할 대상이 현장에 없습니다.'; end if;
    if v_dest='hand' then
      v_attack_id := nullif(p_payload ->> 'source_instance_id','');
      select e.value into v_card from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_attack_id;
      if v_card is null then raise exception '손패에서 세트할 카드를 찾을 수 없습니다.'; end if;
      select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id'<>v_attack_id),'[]'::jsonb) into v_hand_new from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) with ordinality e(value,ordinality);
      update public.room_player_game_states gs set hand=v_hand_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
    elsif v_dest='remove' then
      v_attack_id := nullif(p_payload ->> 'source_instance_id','');
      select e.value into v_card from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_attack_id;
      if v_card is null then raise exception '리무브 영역에서 세트할 카드를 찾을 수 없습니다.'; end if;
      select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id'<>v_attack_id),'[]'::jsonb) into v_remove_new from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
      update public.room_player_game_states gs set remove_cards=v_remove_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
      update public.room_player_turn_boards tb set remove_count=greatest(0,coalesce(tb.remove_count,0)-1),updated_at=now() where tb.room_id=p_room_id and tb.user_id=v_user;
    elsif v_dest='deck_top' then
      if jsonb_array_length(coalesce(v_game.deck_order,'[]'::jsonb))<1 then raise exception '덱에 세트할 카드가 없습니다.'; end if;
      v_card := v_game.deck_order -> 0;
      select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.ordinality>1),'[]'::jsonb) into v_deck_new from jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb)) with ordinality e(value,ordinality);
      update public.room_player_game_states gs set deck_order=v_deck_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
    else raise exception '손패, 리무브, 덱 위 중에서 세트 카드를 선택해 주세요.'; end if;
    if lower(coalesce(v_card ->> 'card_type','')) not in ('event','character') then raise exception '캐릭터 또는 이벤트 카드만 세트할 수 있습니다.'; end if;
    v_card := (v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving') || jsonb_build_object('face_up',coalesce((p_payload ->> 'face_up')::boolean,false),'set_owner_user_id',v_user,'host_instance_id',v_id);
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id'=v_id then e.value || jsonb_build_object('set_cards',coalesce(e.value -> 'set_cards','[]'::jsonb)||jsonb_build_array(v_card)) else e.value end order by e.ordinality),'[]'::jsonb) into v_field_new
      from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_turn_boards tb set field_cards=v_field_new,updated_at=now() where tb.room_id=p_room_id and tb.user_id=v_owner_id;
    update public.room_match_states m set state_version=state_version+1,last_action_label=format('카드 1장을 현장 카드 아래에 %s으로 세트했습니다.',case when coalesce((p_payload ->> 'face_up')::boolean,false) then '앞면' else '뒷면' end) where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'stack_remove_under_field' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_owner_id := coalesce(nullif(p_payload ->> 'host_owner_user_id','')::uuid,v_user);
    v_id := nullif(p_payload ->> 'host_instance_id','');
    v_attack_id := nullif(p_payload ->> 'source_instance_id','');
    select e.value into v_card from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_attack_id;
    if v_card is null then raise exception '리무브 영역에서 겹칠 카드를 찾을 수 없습니다.'; end if;
    select * into v_opponent_board from public.room_player_turn_boards tb where tb.room_id=p_room_id and tb.user_id=v_owner_id for update;
    if not exists(select 1 from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id) then raise exception '겹쳐 둘 현장 카드를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id'<>v_attack_id),'[]'::jsonb) into v_remove_new from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs set remove_cards=v_remove_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id'=v_id then e.value || jsonb_build_object('stacked_cards',coalesce(e.value -> 'stacked_cards','[]'::jsonb)||jsonb_build_array((v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving')||jsonb_build_object('face_up',coalesce((p_payload ->> 'face_up')::boolean,true),'set_owner_user_id',v_user,'host_instance_id',v_id)) ) else e.value end order by e.ordinality),'[]'::jsonb) into v_field_new
      from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_turn_boards tb set field_cards=v_field_new,updated_at=now() where tb.room_id=p_room_id and tb.user_id=v_owner_id;
    update public.room_player_turn_boards tb set remove_count=greatest(0,coalesce(tb.remove_count,0)-1),updated_at=now() where tb.room_id=p_room_id and tb.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,last_action_label='리무브 카드 1장을 현장 카드 아래에 겹쳤습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'move_set_card_to_hand' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_owner_id := coalesce(nullif(p_payload ->> 'host_owner_user_id','')::uuid,v_user);
    if v_owner_id <> v_user then raise exception '자신의 세트 카드만 손패로 가져올 수 있습니다.'; end if;
    v_id := nullif(p_payload ->> 'host_instance_id','');
    v_attack_id := nullif(p_payload ->> 'set_instance_id','');

    select * into v_board from public.room_player_turn_boards b
      where b.room_id=p_room_id and b.user_id=v_owner_id for update;
    if not found then raise exception '세트 카드 소유자의 보드를 찾을 수 없습니다.'; end if;
    select e.value into v_target
      from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id;
    if v_target is null then raise exception '세트 카드를 놓은 현장 카드를 찾을 수 없습니다.'; end if;
    select e.value into v_card
      from jsonb_array_elements(coalesce(v_target -> 'set_cards','[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_attack_id;
    if v_card is null then raise exception '선택한 세트 카드를 찾을 수 없습니다.'; end if;
    if coalesce(v_card ->> 'set_owner_user_id',v_user::text) <> v_user::text then
      raise exception '다른 플레이어가 세트한 카드는 손패로 가져올 수 없습니다.';
    end if;

    select coalesce(jsonb_agg(
      case when e.value ->> 'instance_id'=v_id then e.value || jsonb_build_object(
        'set_cards',coalesce((
          select jsonb_agg(sc.value order by sc.ordinality)
          from jsonb_array_elements(coalesce(e.value -> 'set_cards','[]'::jsonb)) with ordinality sc(value,ordinality)
          where sc.value ->> 'instance_id' is distinct from v_attack_id
        ),'[]'::jsonb)
      ) else e.value end order by e.ordinality),'[]'::jsonb)
      into v_field_new
      from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_turn_boards b set field_cards=v_field_new,updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_owner_id;
    update public.room_player_game_states gs
      set hand=coalesce(gs.hand,'[]'::jsonb)||jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving' - 'face_up' - 'host_instance_id' - 'set_owner_user_id'),
          updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_owner_id;
    update public.room_match_states m set state_version=state_version+1,
      last_action_label='선택한 세트 카드를 손패로 가져왔습니다.'
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'reveal_set_card' then
    v_owner_id := coalesce(nullif(p_payload ->> 'host_owner_user_id','')::uuid,v_user);
    v_id := nullif(p_payload ->> 'host_instance_id','');
    v_attack_id := nullif(p_payload ->> 'set_instance_id','');
    select * into v_opponent_board from public.room_player_turn_boards tb where tb.room_id=p_room_id and tb.user_id=v_owner_id for update;
    if not found then raise exception '세트 카드 소유자의 보드를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id'=v_id then e.value || jsonb_build_object('set_cards',coalesce((select jsonb_agg(case when sc.value ->> 'instance_id'=v_attack_id then sc.value || jsonb_build_object('face_up',true) else sc.value end order by sc.ordinality) from jsonb_array_elements(coalesce(e.value -> 'set_cards','[]'::jsonb)) with ordinality sc(value,ordinality)),'[]'::jsonb)) else e.value end order by e.ordinality),'[]'::jsonb) into v_field_new
      from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    if not exists(select 1 from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) host(value) cross join lateral jsonb_array_elements(coalesce(host.value -> 'set_cards','[]'::jsonb)) sc(value) where host.value ->> 'instance_id'=v_id and sc.value ->> 'instance_id'=v_attack_id and coalesce((sc.value ->> 'face_up')::boolean,false)=false) then raise exception '뒷면 세트 카드를 찾을 수 없습니다.'; end if;
    update public.room_player_turn_boards tb set field_cards=v_field_new,updated_at=now() where tb.room_id=p_room_id and tb.user_id=v_owner_id;
    update public.room_match_states m set state_version=state_version+1,last_action_label='세트 카드를 앞면으로 공개했습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- The file's newest card is publicly revealed to both players before it moves to remove.
  if p_action = 'remove_top_file' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    if jsonb_array_length(coalesce(v_game.file_cards,'[]'::jsonb)) < 1 then raise exception '파일 에이리어가 비어 있습니다.'; end if;
    v_card := v_game.file_cards -> (jsonb_array_length(v_game.file_cards)-1);
    v_pending := jsonb_build_object(
      'type','file_remove_reveal',
      'source_user_id',v_user::text,
      'cards',jsonb_build_array(v_card),
      'acknowledged_user_ids','[]'::jsonb
    );
    update public.room_match_states m set pending_action=v_pending,state_version=state_version+1,
      last_action_label='파일 맨 위 카드를 양쪽 플레이어에게 공개했습니다. 두 사람 모두 확인하면 리무브로 이동합니다.'
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- File area top is the last JSON array item, matching the UI order.
  if p_action = 'take_top_file_to_hand' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    if jsonb_array_length(coalesce(v_game.file_cards,'[]'::jsonb))<1 then raise exception '파일 에이리어가 비어 있습니다.'; end if;
    v_card := (v_game.file_cards -> (jsonb_array_length(v_game.file_cards)-1)) - 'face_up';
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.ordinality < jsonb_array_length(coalesce(v_game.file_cards,'[]'::jsonb))),'[]'::jsonb) into v_files_new
      from jsonb_array_elements(coalesce(v_game.file_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs set file_cards=v_files_new,hand=coalesce(gs.hand,'[]'::jsonb)||jsonb_build_array(v_card),updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_player_turn_boards tb set file_count=greatest(0,coalesce(tb.file_count,0)-1),updated_at=now() where tb.room_id=p_room_id and tb.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,last_action_label='파일 맨 위 카드를 손패로 가져왔습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'reveal_top_file' then
    if jsonb_array_length(coalesce(v_game.file_cards,'[]'::jsonb))<1 then raise exception '파일 에이리어가 비어 있습니다.'; end if;
    v_i := jsonb_array_length(v_game.file_cards)-1;
    v_card := v_game.file_cards -> v_i;
    if coalesce((v_card ->> 'face_up')::boolean,false) then raise exception '파일 맨 위 카드는 이미 앞면입니다.'; end if;
    select coalesce(jsonb_agg(case when e.ordinality=v_i+1 then e.value || jsonb_build_object('face_up',true) else e.value end order by e.ordinality),'[]'::jsonb) into v_files_new
      from jsonb_array_elements(coalesce(v_game.file_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_game_states gs set file_cards=v_files_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,last_action_label='파일 맨 위 카드를 앞면으로 공개했습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'move_hand_card' then
    v_id := nullif(p_payload ->> 'instance_id', '');
    v_dest := lower(coalesce(p_payload ->> 'destination', ''));
    if v_dest not in ('deck', 'deck_top', 'remove', 'file_top', 'file_bottom') then raise exception '손패 이동 목적지를 선택해 주세요.'; end if;
    select e.value into v_card from jsonb_array_elements(coalesce(v_game.hand, '[]'::jsonb)) e(value) where e.value ->> 'instance_id' = v_id;
    if v_card is null then raise exception '손패에서 이동할 카드를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id), '[]'::jsonb)
      into v_hand_new from jsonb_array_elements(coalesce(v_game.hand, '[]'::jsonb)) with ordinality e(value, ordinality);
    if v_dest in ('deck','deck_top') then
      update public.room_player_game_states g set hand = v_hand_new, deck_order = case when v_dest='deck_top' then jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving') || coalesce(g.deck_order, '[]'::jsonb) else coalesce(g.deck_order, '[]'::jsonb) || jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving') end, updated_at = now()
      where g.room_id = p_room_id and g.user_id = v_user;
    elsif v_dest in ('file_top','file_bottom') then
      update public.room_player_game_states g set hand=v_hand_new,
        file_cards=case when v_dest='file_top' then coalesce(g.file_cards,'[]'::jsonb)||jsonb_build_array((v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving')||jsonb_build_object('face_up',true)) else jsonb_build_array((v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving')||jsonb_build_object('face_up',true))||coalesce(g.file_cards,'[]'::jsonb) end, updated_at=now()
      where g.room_id=p_room_id and g.user_id=v_user;
      update public.room_player_turn_boards b set file_count=coalesce(file_count,0)+1,updated_at=now() where b.room_id=p_room_id and b.user_id=v_user;
    elsif v_dest='remove' then
      update public.room_player_game_states g set hand = v_hand_new, remove_cards = coalesce(g.remove_cards, '[]'::jsonb) || jsonb_build_array(v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving'), updated_at = now()
      where g.room_id = p_room_id and g.user_id = v_user;
      update public.room_player_turn_boards b set remove_count = remove_count + 1, updated_at = now() where b.room_id = p_room_id and b.user_id = v_user;
    end if;
    update public.room_match_states m set state_version = state_version + 1, last_action_label = format('손패 카드를 %s 영역으로 이동했습니다.', case v_dest when 'deck_top' then '덱 위' when 'deck' then '덱 아래' when 'file_top' then '파일 맨 위(앞면)' when 'file_bottom' then '파일 맨 아래(앞면)' when 'remove' then '리무브' else v_dest end) where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'move_hand_card_to_evidence' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    select e.value into v_card
      from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id;
    if v_card is null then raise exception '손패에서 증거로 이동할 카드를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id' is distinct from v_id),'[]'::jsonb)
      into v_hand_new
      from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) with ordinality e(value,ordinality);
    v_card := (v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving' - 'face_up' - 'host_instance_id' - 'set_owner_user_id')
      || jsonb_build_object('face_up',coalesce(nullif(p_payload ->> 'face_up','')::boolean,false));
    update public.room_player_game_states gs
      set hand=v_hand_new,evidence_cards=coalesce(gs.evidence_cards,'[]'::jsonb)||jsonb_build_array(v_card),updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_player_turn_boards b set evidence_count=coalesce(b.evidence_count,0)+1,updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,
      last_action_label=format('손패 카드 1장을 증거 에이리어에 %s으로 이동했습니다.',case when coalesce((v_card ->> 'face_up')::boolean,false) then '앞면' else '뒷면' end)
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'gain_evidence_for_opponent_from_deck' then
    if v_match.pending_action is not null then
      raise exception '진행 중인 응답을 먼저 완료해 주세요.';
    end if;

    v_amount := coalesce(nullif(p_payload ->> 'count','')::integer,1);
    if v_amount < 1 or v_amount > 20 then
      raise exception '상대 증거 획득 장수는 1~20 사이로 지정해 주세요.';
    end if;

    select rp.user_id into v_other_user
      from public.room_players rp
      where rp.room_id=p_room_id and rp.user_id<>v_user
      limit 1;
    if v_other_user is null then
      raise exception '상대 플레이어를 찾을 수 없습니다.';
    end if;

    select * into v_opponent_game
      from public.room_player_game_states gs
      where gs.room_id=p_room_id and gs.user_id=v_other_user
      for update;
    if not found then
      raise exception '상대의 비공개 게임 상태를 찾을 수 없습니다.';
    end if;

    if jsonb_array_length(coalesce(v_opponent_game.deck_order,'[]'::jsonb)) < v_amount then
      raise exception '상대 덱에 증거로 가져올 카드가 부족합니다. 현재 %장입니다.',
        jsonb_array_length(coalesce(v_opponent_game.deck_order,'[]'::jsonb));
    end if;

    for v_i in 1..v_amount loop
      perform public.draw_private_turn_card(p_room_id,v_other_user,'evidence');
    end loop;

    update public.room_match_states m
      set state_version=state_version+1,
          last_action_label=format('수동 효과 처리: 상대가 자신의 덱 맨 위 카드 %s장을 증거 에이리어로 가져왔습니다.',v_amount)
      where m.room_id=p_room_id;

    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'gain_evidence_from_deck' then
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    if jsonb_array_length(coalesce(v_game.deck_order,'[]'::jsonb)) < 1 then raise exception '증거로 가져올 덱 카드가 없습니다.'; end if;
    perform public.draw_private_turn_card(p_room_id,v_user,'evidence');
    update public.room_match_states m set state_version=state_version+1,
      last_action_label='내 덱 맨 위 카드 1장을 증거 에이리어로 가져왔습니다.'
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'shuffle_deck' then
    select coalesce(jsonb_agg(e.value order by random()),'[]'::jsonb) into v_deck_new
      from jsonb_array_elements(coalesce(v_game.deck_order,'[]'::jsonb)) e(value);
    update public.room_player_game_states gs set deck_order=v_deck_new,updated_at=now() where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_match_states m set state_version=state_version+1,last_action_label='내 덱을 전체 셔플했습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'add_ap_bonus' then
    v_owner_id := coalesce(nullif(p_payload ->> 'owner_user_id','')::uuid,v_user);
    v_id := nullif(p_payload ->> 'instance_id','');
    v_amount := coalesce(nullif(p_payload ->> 'amount','')::integer,0);
    if v_amount < 1 or v_amount > 10000 then raise exception 'AP 추가 수치는 1~10000 사이로 입력해 주세요.'; end if;
    if not exists(select 1 from public.room_players rp where rp.room_id=p_room_id and rp.user_id=v_owner_id) then raise exception 'AP 추가 대상의 소유자를 찾을 수 없습니다.'; end if;
    select * into v_board from public.room_player_turn_boards b where b.room_id=p_room_id and b.user_id=v_owner_id for update;
    if not found then raise exception 'AP 추가 대상 보드를 찾을 수 없습니다.'; end if;
    if not exists(select 1 from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id and coalesce(e.value ->> 'card_type','')='character') then raise exception 'AP를 추가할 현장 캐릭터를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id'=v_id then e.value || jsonb_build_object('ap_bonus',coalesce(nullif(e.value ->> 'ap_bonus','')::integer,0)+v_amount) else e.value end order by e.ordinality),'[]'::jsonb)
      into v_new_status_field from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_turn_boards b set field_cards=v_new_status_field,updated_at=now() where b.room_id=p_room_id and b.user_id=v_owner_id;
    update public.room_match_states m set state_version=state_version+1,last_action_label=format('효과 처리: 캐릭터 한 장의 AP를 이번 턴 동안 +%s 했습니다.',v_amount) where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'rest_character_manual' then
    v_owner_id := coalesce(nullif(p_payload ->> 'owner_user_id','')::uuid,v_user);
    v_id := nullif(p_payload ->> 'instance_id','');
    select * into v_board from public.room_player_turn_boards b where b.room_id=p_room_id and b.user_id=v_owner_id for update;
    if not found then raise exception '슬립 대상 보드를 찾을 수 없습니다.'; end if;
    select e.value into v_card from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id and coalesce(e.value ->> 'card_type','')='character';
    if v_card is null then raise exception '슬립할 현장 캐릭터를 찾을 수 없습니다.'; end if;
    if coalesce(v_card ->> 'status','active') = 'rested'
        or (coalesce((v_card ->> 'rested')::boolean,false) and coalesce(v_card ->> 'status','active') <> 'stunned') then
      raise exception '이미 슬립 상태인 캐릭터입니다.';
    end if;
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id'=v_id then e.value || jsonb_build_object('rested',true,'status','rested') else e.value end order by e.ordinality),'[]'::jsonb)
      into v_new_status_field from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_turn_boards b set field_cards=v_new_status_field,updated_at=now() where b.room_id=p_room_id and b.user_id=v_owner_id;
    update public.room_match_states m set state_version=state_version+1,last_action_label=format('효과 처리: %s 캐릭터를 수동으로 슬립 상태로 만들었습니다.',coalesce(v_card ->> 'key','선택한')) where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'activate_character' then
    v_owner_id := coalesce(nullif(p_payload ->> 'owner_user_id','')::uuid,v_user);
    v_id := nullif(p_payload ->> 'instance_id','');
    select * into v_board from public.room_player_turn_boards b where b.room_id=p_room_id and b.user_id=v_owner_id for update;
    if not found or not exists(select 1 from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id and coalesce(e.value ->> 'card_type','')='character') then raise exception '액티브로 되돌릴 현장 캐릭터를 찾을 수 없습니다.'; end if;
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id'=v_id then e.value || jsonb_build_object('rested',false,'status','active','summoned_this_turn',coalesce((e.value ->> 'summoned_this_turn')::boolean,false)) else e.value end order by e.ordinality),'[]'::jsonb)
      into v_new_status_field from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_turn_boards b set field_cards=v_new_status_field,updated_at=now() where b.room_id=p_room_id and b.user_id=v_owner_id;
    update public.room_match_states m set state_version=state_version+1,last_action_label='효과 처리: 선택한 캐릭터를 액티브 상태로 되돌렸습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'guard_with_character' then
    if v_match.pending_action ->> 'type' is distinct from 'evidence_attack'
       or v_match.pending_action ->> 'target_user_id' is distinct from v_user::text then
      raise exception '현재 이 공격에 응답할 수 없습니다.';
    end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    select e.value into v_card
      from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id
        and coalesce(e.value ->> 'card_type','')='character';
    if v_card is null then raise exception '가드할 캐릭터를 찾을 수 없습니다.'; end if;
    if coalesce((v_card ->> 'rested')::boolean,false)
       or coalesce(v_card ->> 'status','active') in ('rested','stunned') then
      raise exception '액티브 상태의 캐릭터만 가드할 수 있습니다.';
    end if;
    IF EXISTS(
      SELECT 1 FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) g(value)
      WHERE public.private_card_effect_is_character_v1(g.value)
        AND public.private_card_effect_is_active_v1(g.value)
        AND public.private_card_effect_has_keyword_v1(g.value,'must_guard')
    ) AND NOT public.private_card_effect_has_keyword_v1(v_card,'must_guard') THEN
      RAISE EXCEPTION '가드할 수 있는 강제 가드 캐릭터가 있습니다. 해당 캐릭터로 가드해야 합니다.';
    END IF;
    select * into v_opponent_board
      from public.room_player_turn_boards b
      where b.room_id=p_room_id
        and b.user_id=(v_match.pending_action ->> 'attacker_user_id')::uuid
      for update;
    if not found then raise exception '증거를 공격한 플레이어의 보드를 찾을 수 없습니다.'; end if;
    select e.value into v_attacker
      from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_match.pending_action ->> 'attacker_instance_id'
        and coalesce(e.value ->> 'card_type','')='character';
    if v_attacker is null then raise exception '증거 공격에 사용한 캐릭터를 찾을 수 없습니다.'; end if;

    select coalesce(jsonb_agg(
      case when e.value ->> 'instance_id'=v_id
        then e.value || jsonb_build_object('rested',true,'status','rested')
        else e.value end
      order by e.ordinality),'[]'::jsonb)
      into v_new_status_field
      from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_turn_boards b
      set field_cards=v_new_status_field,updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_user;

    v_pending := v_match.pending_action || jsonb_build_object(
      'type','character_contact',
      'target_instance_id',v_id,
      'attacker_ap',coalesce(nullif(v_attacker ->> 'ap','')::numeric,0)+coalesce(nullif(v_attacker ->> 'ap_bonus','')::numeric,0),
      'target_ap',coalesce(nullif(v_card ->> 'ap','')::numeric,0)+coalesce(nullif(v_card ->> 'ap_bonus','')::numeric,0),
      'attacker_bonus',0,'target_bonus',0,
      'attacker_cut_in_used',false,'target_cut_in_used',false,
      'attacker_cut_in_passed',false,'target_cut_in_passed',false,
      'cut_in_used',false,'guarded_contact',true,'guarded_evidence_attack',true,
      'guarded_evidence_instance_id',coalesce(
        (v_game.evidence_cards -> (jsonb_array_length(coalesce(v_game.evidence_cards,'[]'::jsonb))-1)) ->> 'instance_id',''
      )
    );
    v_pending := jsonb_set(v_pending,'{cut_in_priority_user_id}',to_jsonb(
      case when coalesce(nullif(v_pending ->> 'target_ap','')::numeric,0)
                  <= coalesce(nullif(v_pending ->> 'attacker_ap','')::numeric,0)
           then v_pending ->> 'target_user_id' else v_pending ->> 'attacker_user_id' end
    ));
    v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(
      case when coalesce(nullif(v_pending ->> 'target_ap','')::numeric,0)
                  <= coalesce(nullif(v_pending ->> 'attacker_ap','')::numeric,0)
           then v_pending ->> 'target_user_id' else v_pending ->> 'attacker_user_id' end
    ));
    update public.room_match_states m
      set pending_action=v_pending,state_version=state_version+1,
          last_action_label=format('증거 공격을 %s로 가드했습니다. 가드 캐릭터는 슬립 상태이며 양쪽의 컷인 선택 후 AP를 비교합니다.',coalesce(v_card ->> 'key','캐릭터'))
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'stun_character' then
    v_owner_id := coalesce(nullif(p_payload ->> 'owner_user_id', '')::uuid, v_user);
    v_id := nullif(p_payload ->> 'instance_id', '');
    if not exists (select 1 from public.room_players rp where rp.room_id = p_room_id and rp.user_id = v_owner_id) then raise exception '스턴 대상 소유자를 찾을 수 없습니다.'; end if;
    select * into v_board from public.room_player_turn_boards b where b.room_id = p_room_id and b.user_id = v_owner_id for update;
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id' = v_id then e.value || jsonb_build_object('status','stunned','rested',true,'summoned_this_turn',false) else e.value end order by e.ordinality), '[]'::jsonb)
      into v_field_new from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) with ordinality e(value, ordinality);
    if not exists (select 1 from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) e(value) where e.value ->> 'instance_id' = v_id) then raise exception '스턴할 현장 캐릭터를 찾을 수 없습니다.'; end if;
    update public.room_player_turn_boards b set field_cards = v_field_new, updated_at = now() where b.room_id = p_room_id and b.user_id = v_owner_id;
    update public.room_match_states m set state_version = state_version + 1, last_action_label = '효과 처리: 선택한 캐릭터를 스턴(180도 회전) 상태로 만들었습니다.' where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'play_character' then
    if v_match.current_turn_user_id <> v_user or v_match.turn_step <> 'main' or v_match.pending_action is not null then raise exception '자신의 메인 단계에서만 등장할 수 있습니다.'; end if;
    if coalesce(v_board.base_card_played_this_turn, false) then raise exception '이번 턴의 기본 카드 사용을 이미 완료했습니다. 추가 카드는 넥스트 힌트를 사용해 주세요.'; end if;
    if coalesce(v_board.base_character_played_this_turn, v_board.character_played_this_turn, false) then raise exception '이번 턴에는 이미 기본 캐릭터를 등장했습니다.'; end if;
    v_id := nullif(p_payload ->> 'instance_id', '');
    select e.value into v_card from jsonb_array_elements(coalesce(v_game.hand, '[]'::jsonb)) e(value) where e.value ->> 'instance_id' = v_id;
    if v_card is null or coalesce(v_card ->> 'card_type', '') <> 'character' then raise exception '손패에서 등장할 캐릭터를 찾을 수 없습니다.'; end if;
    if jsonb_array_length(coalesce(v_board.field_cards, '[]'::jsonb)) >= 5
      and not (upper(coalesce(v_card ->> 'rarity', '')) IN ('MR','MRP')
        and exists (select 1 from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) e(value) where upper(coalesce(e.value ->> 'rarity', '')) IN ('MR','MRP')))
    then IF (
    SELECT count(*)
    FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) AS field_card(value)
    WHERE upper(coalesce(field_card.value ->> 'card_type','')) = 'CHARACTER'
  ) >= 5 THEN
    RAISE EXCEPTION '현장 캐릭터 수 제한을 초과했습니다.';
  END IF; end if;
    v_cost_limit := v_board.file_count + case when v_board.partner_assist_used then 1 else 0 end;
    if coalesce(nullif(v_card ->> 'cost', '')::numeric, 0) > v_cost_limit then raise exception '현재 레벨 상한(%)을 초과합니다.', v_cost_limit; end if;
    if upper(coalesce(v_card ->> 'rarity', '')) IN ('MR','MRP') then perform public.clear_private_field_mr_for_deployment(p_room_id, v_user); end if;
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'instance_id' <> v_id), '[]'::jsonb) into v_hand_new
    from jsonb_array_elements(coalesce(v_game.hand, '[]'::jsonb)) with ordinality e(value, ordinality);
    update public.room_player_game_states g set hand = v_hand_new, updated_at = now() where g.room_id = p_room_id and g.user_id = v_user;
    update public.room_player_turn_boards b set field_cards = coalesce(b.field_cards, '[]'::jsonb) || jsonb_build_array(v_card || jsonb_build_object('rested',false,'status','active','summoned_this_turn',true,'ap_bonus',0)), character_played_this_turn = true, base_character_played_this_turn = true, base_action_done = true, base_card_played_this_turn = true, updated_at = now()
    where b.room_id = p_room_id and b.user_id = v_user;
    update public.room_match_states m set state_version = state_version + 1, last_action_label = '캐릭터를 현장에 등장했습니다. 새로 등장한 카드는 기본적으로 이번 턴에 행동할 수 없습니다.' where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'partner_deduce' then
    if v_match.current_turn_user_id <> v_user or v_match.turn_step <> 'main' or v_match.pending_action is not null then raise exception '자신의 메인 단계에서만 파트너 추리를 할 수 있습니다.'; end if;
    if v_board.partner_rested then raise exception '파트너는 이번 턴에 이미 행동했습니다.'; end if;
    update public.room_player_turn_boards b set partner_rested = true, partner_deduction_used = true, base_action_done = true, updated_at = now() where b.room_id = p_room_id and b.user_id = v_user;
    perform public.draw_private_turn_card(p_room_id, v_user, 'evidence');
    update public.room_match_states m set state_version = state_version + 1, last_action_label = '파트너 추리: 증거 1장을 획득했습니다.' where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'investigate' then
    
if ((v_match.current_turn_user_id <> v_user) AND NOT EXISTS (
      SELECT 1
      FROM public.room_player_turn_boards b
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) c(value)
      LEFT JOIN LATERAL jsonb_array_elements(
        coalesce(c.value->'dsl_keywords','[]'::jsonb)
        || coalesce(c.value->'dsl_continuous_keywords','[]'::jsonb)
      ) k(value) ON true
      WHERE b.room_id=p_room_id AND b.user_id=v_user
        AND c.value->>'instance_id'=p_payload->>'instance_id'
        AND (
          lower(coalesce(k.value->>'keyword',k.value#>>'{}',''))
            IN ('haya','swift','신속','迅速','질풍','疾風')
          OR public.private_card_effect_matches_id_v1(c.value,'["0390"]'::jsonb)
        )
    )) OR v_match.turn_step <> 'main' OR v_match.pending_action is not null then
  raise exception '자신의 메인 단계가 아니면 해당 카드의 별도 즉시 추리 효과가 필요합니다.';
end if;

    v_id := nullif(p_payload ->> 'instance_id', '');
    v_amount := coalesce(nullif(p_payload ->> 'evidence_count', '')::integer, 0);
    if v_amount < 0 or v_amount > 3 then raise exception '캐릭터 추리 증거 수는 0~3장입니다.'; end if;
    select e.value into v_card from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) e(value) where e.value ->> 'instance_id' = v_id;
    if v_card is null or coalesce(v_card ->> 'card_type', '') <> 'character' then raise exception '추리할 캐릭터를 찾을 수 없습니다.'; end if;
    if coalesce((v_card ->> 'rested')::boolean, false) or coalesce(v_card ->> 'status','') in ('rested','stunned') then raise exception '슬립/스턴 상태의 캐릭터는 추리할 수 없습니다.'; end if;
    
if coalesce((v_card ->> 'summoned_this_turn')::boolean, false)
   and coalesce((p_payload ->> 'allow_newly_played')::boolean, false) is not true
   and NOT EXISTS (
     SELECT 1
     FROM jsonb_array_elements(
       coalesce(v_card->'dsl_keywords','[]'::jsonb)
       || coalesce(v_card->'dsl_continuous_keywords','[]'::jsonb)
     ) k(value)
     WHERE lower(coalesce(k.value->>'keyword',k.value#>>'{}',''))
       IN ('haya','swift','신속','迅速','질풍','疾風')
   ) then
  raise exception '이번 턴에 등장한 캐릭터는 기본적으로 추리할 수 없습니다.';
end if;

    select rp.user_id into v_other_user from public.room_players rp where rp.room_id = p_room_id and rp.user_id <> v_user limit 1;
    select * into v_opponent_board from public.room_player_turn_boards b where b.room_id = p_room_id and b.user_id = v_other_user for update;
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id' = v_id then e.value || jsonb_build_object('rested',true,'status','rested') else e.value end order by e.ordinality), '[]'::jsonb)
      into v_new_status_field from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) with ordinality e(value, ordinality);
    update public.room_player_turn_boards b set field_cards = v_new_status_field, base_action_done = true, updated_at = now() where b.room_id = p_room_id and b.user_id = v_user;
    if v_amount > 0 and exists (
      select 1 from jsonb_array_elements(coalesce(v_opponent_board.field_cards, '[]'::jsonb)) e(value)
      where coalesce((e.value ->> 'rested')::boolean, false) = false
        and coalesce(e.value ->> 'status','active') = 'active'
        and coalesce((e.value ->> 'summoned_this_turn')::boolean, false) = false
        and coalesce(nullif(e.value ->> 'mislead_value','')::integer, 0) > 0
    ) then
      v_pending := jsonb_build_object('type','mislead_response','investigator_user_id',v_user,'investigator_instance_id',v_id,'target_user_id',v_other_user,'evidence_count',v_amount);
      update public.room_match_states m set pending_action = v_pending, state_version = state_version + 1,
        last_action_label = '추리 선언: 상대에게 액티브 미스리드 사용 기회가 있습니다.' where m.room_id = p_room_id;
    else
      for v_i in 1..v_amount loop perform public.draw_private_turn_card(p_room_id, v_user, 'evidence'); end loop;
      update public.room_match_states m set state_version = state_version + 1, last_action_label = format('캐릭터 추리: 증거 %s장을 획득했습니다.', v_amount) where m.room_id = p_room_id;
    end if;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'pass_mislead' then
    if v_match.pending_action ->> 'type' <> 'mislead_response' or v_match.pending_action ->> 'target_user_id' <> v_user::text then raise exception '현재 미스리드에 응답할 수 없습니다.'; end if;
    v_target_user_id := (v_match.pending_action ->> 'investigator_user_id')::uuid;
    v_amount := coalesce(nullif(v_match.pending_action ->> 'evidence_count','')::integer,0);
    for v_i in 1..v_amount loop perform public.draw_private_turn_card(p_room_id, v_target_user_id, 'evidence'); end loop;
    update public.room_match_states m set pending_action = null, state_version = state_version + 1, last_action_label = format('미스리드 없이 추리를 진행했습니다. 증거 %s장을 획득했습니다.',v_amount) where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'resolve_mislead' then
    if v_match.pending_action ->> 'type' <> 'mislead_response' or v_match.pending_action ->> 'target_user_id' <> v_user::text then raise exception '현재 미스리드에 응답할 수 없습니다.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    select e.value into v_card from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) e(value) where e.value ->> 'instance_id' = v_id;
    if v_card is null or coalesce((v_card ->> 'rested')::boolean,false) or coalesce(v_card ->> 'status','active') <> 'active' then raise exception '액티브 상태의 미스리드 캐릭터를 선택해 주세요.'; end if;
    if coalesce((v_card ->> 'summoned_this_turn')::boolean,false) and coalesce((p_payload ->> 'allow_newly_played')::boolean,false) is not true then raise exception '이번 턴에 등장한 캐릭터의 효과 예외 옵션을 켜 주세요.'; end if;
    v_mr_value := greatest(0,coalesce(nullif(v_card ->> 'mislead_value','')::integer,0));
    if v_mr_value < 1 then raise exception '이 카드의 미스리드 수치를 확인할 수 없습니다.'; end if;
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id' = v_id then e.value || jsonb_build_object('rested',true,'status','rested') else e.value end order by e.ordinality), '[]'::jsonb)
      into v_new_status_field from jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) with ordinality e(value, ordinality);
    update public.room_player_turn_boards b set field_cards = v_new_status_field, base_action_done = true, updated_at = now() where b.room_id = p_room_id and b.user_id = v_user;
    v_target_user_id := (v_match.pending_action ->> 'investigator_user_id')::uuid;
    v_amount := greatest(0,coalesce(nullif(v_match.pending_action ->> 'evidence_count','')::integer,0) - v_mr_value);
    for v_i in 1..v_amount loop perform public.draw_private_turn_card(p_room_id, v_target_user_id, 'evidence'); end loop;
    update public.room_match_states m set pending_action = null, state_version = state_version + 1,
      last_action_label = format('미스리드 %s 발동: 상대 추리를 %s장 줄여 증거 %s장을 획득하게 했습니다.',v_mr_value,least(v_mr_value,coalesce(nullif(v_match.pending_action ->> 'evidence_count','')::integer,0)),v_amount)
    where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'declare_contact' then
    if v_match.current_turn_user_id <> v_user or v_match.turn_step <> 'main' or v_match.pending_action is not null then raise exception '자신의 메인 단계에서만 컨택할 수 있습니다.'; end if;
    v_attack_id := nullif(p_payload ->> 'attacker_instance_id','');
    v_target_id := nullif(p_payload ->> 'target_instance_id','');
    v_target_user_id := nullif(p_payload ->> 'target_user_id','')::uuid;
    if v_target_user_id is null or v_target_user_id = v_user or not exists(select 1 from public.room_players rp where rp.room_id=p_room_id and rp.user_id=v_target_user_id) then raise exception '상대 캐릭터를 지정해 주세요.'; end if;
    select * into v_opponent_board from public.room_player_turn_boards b where b.room_id=p_room_id and b.user_id=v_target_user_id for update;
    if not found then raise exception '상대 보드를 찾을 수 없습니다.'; end if;
    select e.value into v_attacker from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_attack_id and e.value ->> 'card_type'='character';
    select e.value into v_target from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_target_id and e.value ->> 'card_type'='character';
    if v_attacker is null or v_target is null then raise exception '공격자 또는 대상 캐릭터를 찾을 수 없습니다.'; end if;
    if coalesce((v_attacker ->> 'rested')::boolean,false) or coalesce(v_attacker ->> 'status','active') in ('rested','stunned') then raise exception '슬립/스턴 상태의 캐릭터는 공격할 수 없습니다.'; end if;
    if coalesce((v_attacker ->> 'summoned_this_turn')::boolean,false) and coalesce((p_payload ->> 'allow_newly_played')::boolean,false) is not true then raise exception '이번 턴 등장한 캐릭터는 기본적으로 공격할 수 없습니다.'; end if;
    if coalesce((v_target ->> 'rested')::boolean,false)=false and coalesce(v_target ->> 'status','active')='active'
       and coalesce((p_payload ->> 'allow_active_target')::boolean,false) is not true
       and NOT (
         (
           public.private_card_effect_matches_id_v1(v_attacker,'["0938"]'::jsonb)
           AND public.private_card_effect_level_v1(v_target)>=7
         )
         OR (
           public.private_card_effect_matches_id_v1(v_attacker,'["1123"]'::jsonb)
           AND EXISTS(
             SELECT 1
             FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) bond_card(value)
             WHERE public.private_card_effect_name_matches_v1(bond_card.value,'諸伏景光')
           )
         )
       ) then
      raise exception '기본적으로 슬립/스턴 상태의 상대 캐릭터만 공격할 수 있습니다. 단, 마츠다 진페이는 레벨 7 이상 액티브 캐릭터에도 컨택할 수 있습니다.';
    end if;
    v_pending := jsonb_build_object(
      'type','character_contact_guard','attacker_user_id',v_user,'attacker_instance_id',v_attack_id,
      'target_user_id',v_target_user_id,'target_instance_id',v_target_id,
      'attacker_ap',coalesce(nullif(v_attacker ->> 'ap','')::numeric,0)+coalesce(nullif(v_attacker ->> 'ap_bonus','')::numeric,0),
      'target_ap',coalesce(nullif(v_target ->> 'ap','')::numeric,0)+coalesce(nullif(v_target ->> 'ap_bonus','')::numeric,0),
      'attacker_bonus',0,'target_bonus',0,'cut_in_used',false,'attacker_cut_in_used',false,'target_cut_in_used',false,'next_responder_user_id',v_target_user_id
    );
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id'=v_attack_id then e.value || jsonb_build_object('rested',true,'status','rested') else e.value end order by e.ordinality),'[]'::jsonb)
      into v_new_status_field from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_turn_boards b set field_cards=v_new_status_field,base_action_done=true,updated_at=now() where b.room_id=p_room_id and b.user_id=v_user;
    update public.room_match_states m set pending_action=v_pending,state_version=state_version+1,last_action_label='컨택 선언. 수비자가 가드할 캐릭터를 지정하거나 가드하지 않을 수 있습니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'contact_use_disguise' then
    if v_match.pending_action ->> 'type' is distinct from 'character_contact'
       or v_match.pending_action ->> 'next_responder_user_id' is distinct from v_user::text then
      raise exception '현재 컷인/변장 선택 차례가 아닙니다.';
    end if;

    if v_user::text = v_match.pending_action ->> 'attacker_user_id' then
      if coalesce(nullif(v_match.pending_action ->> 'attacker_cut_in_used','')::boolean,false)
         or coalesce(nullif(v_match.pending_action ->> 'attacker_cut_in_passed','')::boolean,false) then
        raise exception '이미 이 컨택에서 선택을 마쳤습니다.';
      end if;
      v_target_id := v_match.pending_action ->> 'attacker_instance_id';
    elsif v_user::text = v_match.pending_action ->> 'target_user_id' then
      if coalesce(nullif(v_match.pending_action ->> 'target_cut_in_used','')::boolean,false)
         or coalesce(nullif(v_match.pending_action ->> 'target_cut_in_passed','')::boolean,false) then
        raise exception '이미 이 컨택에서 선택을 마쳤습니다.';
      end if;
      v_target_id := v_match.pending_action ->> 'target_instance_id';
    else
      raise exception '컨택 참가자만 변장을 선택할 수 있습니다.';
    end if;

    v_id := nullif(p_payload ->> 'instance_id','');
    select e.value into v_card
      from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id
        and coalesce(e.value ->> 'card_type','')='character';
    if v_card is null then raise exception '손패에서 변장할 캐릭터를 찾을 수 없습니다.'; end if;
    if coalesce(
      nullif(v_card ->> 'disguiseEffect',''),
      nullif(v_card ->> 'disguise_effect',''),
      nullif(v_card ->> 'hensoEffect',''),
      nullif(v_card ->> 'henso',''),
      nullif(v_card #>> '{gameSystemEffects,disguise}',''),
      nullif(v_card #>> '{gameSystemEffects,henso}',''),
      nullif(p_payload ->> 'disguise_effect',''),
      nullif(p_payload ->> 'disguiseEffect',''),
      nullif(v_card #>> '{sourceData,henso}',''),
      nullif(v_card #>> '{sourceData,hensoEffect}','')
    ) is null then
      raise exception '변장 효과가 있는 캐릭터를 선택해 주세요.';
    end if;

    select e.value into v_target
      from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_target_id
        and coalesce(e.value ->> 'card_type','')='character';
    if v_target is null then raise exception '교체할 컨택 캐릭터를 찾을 수 없습니다.'; end if;

    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id' is distinct from v_id),'[]'::jsonb)
      into v_hand_new
      from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) with ordinality e(value,ordinality);
    select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id' is distinct from v_target_id),'[]'::jsonb)
      into v_field_new
      from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    v_field_new := coalesce(v_field_new,'[]'::jsonb) || jsonb_build_array(
      (v_card - 'rested' - 'status' - 'ap_bonus' - 'level_bonus' - 'summoned_this_turn' - 'resolving' - 'face_up' - 'set_owner_user_id' - 'host_instance_id')
      || jsonb_build_object(
        'rested',true,'status',CASE
          WHEN lower(coalesce(v_target->>'status','')) IN ('stunned','stun','스턴') THEN 'stunned'
          ELSE 'rested' END,
        'ap_bonus',coalesce(nullif(v_target->>'ap_bonus','')::numeric,0),
        'dsl_ap_bonus',coalesce(nullif(v_target->>'dsl_ap_bonus','')::numeric,0),
        'summoned_this_turn',true,
        'set_cards',coalesce(v_target->'set_cards','[]'::jsonb),
        'under_cards',coalesce(v_target->'under_cards','[]'::jsonb),
        'stacked_cards',coalesce(v_target->'stacked_cards','[]'::jsonb),
        'dsl_original_abilities_disabled',coalesce(v_target->'dsl_original_abilities_disabled',false),
        'dsl_original_abilities_disabled_until_turn',v_target->'dsl_original_abilities_disabled_until_turn',
        'dsl_keywords',coalesce(v_target->'dsl_keywords','[]'::jsonb),
        'dsl_continuous_keywords',coalesce(v_target->'dsl_continuous_keywords','[]'::jsonb),
        'dsl_bond_name_overrides',coalesce(v_target->'dsl_bond_name_overrides','[]'::jsonb),
        'dsl_return_to_deck_bottom_turn',v_target->'dsl_return_to_deck_bottom_turn',
        'dsl_return_to_deck_bottom_after_user_id',v_target->'dsl_return_to_deck_bottom_after_user_id',
        'haya_activated_turn_number',v_target->'haya_activated_turn_number',
        'mislead_value',coalesce(v_target->'mislead_value',v_card->'mislead_value')
      )
    );

    update public.room_player_game_states gs
      set hand=v_hand_new,
          deck_order=coalesce(gs.deck_order,'[]'::jsonb)||jsonb_build_array(
            v_target - 'rested' - 'status' - 'ap_bonus' - 'dsl_ap_bonus' - 'summoned_this_turn' - 'resolving'
              - 'set_cards' - 'under_cards' - 'stacked_cards' - 'dsl_keywords' - 'dsl_continuous_keywords'
              - 'dsl_original_abilities_disabled' - 'dsl_original_abilities_disabled_until_turn'
              - 'stunned' - 'stun' - 'is_stunned'
              - 'dsl_bond_name_overrides' - 'dsl_return_to_deck_bottom_turn' - 'dsl_return_to_deck_bottom_after_user_id'
              - 'haya_activated_turn_number' - 'mislead_value'
          ),
          updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_player_turn_boards b set field_cards=v_field_new,updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_user;

    v_pending := v_match.pending_action;
    if v_user::text = v_pending ->> 'attacker_user_id' then
      v_pending := jsonb_set(v_pending,'{disguised_original_attacker_instance_id}',to_jsonb(v_target_id));
      v_pending := jsonb_set(v_pending,'{attacker_instance_id}',to_jsonb(v_card ->> 'instance_id'));
      v_pending := jsonb_set(v_pending,'{attacker_ap}',to_jsonb(coalesce(nullif(v_card ->> 'ap','')::numeric,0)+coalesce(nullif(v_card ->> 'ap_bonus','')::numeric,0)));
      v_pending := jsonb_set(v_pending,'{attacker_cut_in_passed}','true'::jsonb);
      v_pending := jsonb_set(v_pending,'{disguise_replaced_attacker}','true'::jsonb);
      v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(v_pending ->> 'target_user_id'));
    else
      v_pending := jsonb_set(v_pending,'{disguised_original_target_instance_id}',to_jsonb(v_target_id));
      v_pending := jsonb_set(v_pending,'{target_instance_id}',to_jsonb(v_card ->> 'instance_id'));
      v_pending := jsonb_set(v_pending,'{target_ap}',to_jsonb(coalesce(nullif(v_card ->> 'ap','')::numeric,0)+coalesce(nullif(v_card ->> 'ap_bonus','')::numeric,0)));
      v_pending := jsonb_set(v_pending,'{target_cut_in_passed}','true'::jsonb);
      v_pending := jsonb_set(v_pending,'{disguise_replaced_target}','true'::jsonb);
      v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(v_pending ->> 'attacker_user_id'));
    end if;

    -- B02038P (internal 0205): on disguise, draw one and gain AP+1000 for this contact.
    IF public.private_card_effect_matches_id_v1(v_card,'["0205"]'::jsonb) THEN
      PERFORM public.draw_private_turn_card(p_room_id,v_user,'hand');
      IF v_user::text=v_pending->>'attacker_user_id' THEN
        v_pending:=jsonb_set(v_pending,'{attacker_ap}',to_jsonb(coalesce((v_pending->>'attacker_ap')::numeric,0)+1000));
      ELSE
        v_pending:=jsonb_set(v_pending,'{target_ap}',to_jsonb(coalesce((v_pending->>'target_ap')::numeric,0)+1000));
      END IF;
    END IF;

    if (
      coalesce(nullif(v_pending ->> 'attacker_cut_in_used','')::boolean,false)
      or coalesce(nullif(v_pending ->> 'attacker_cut_in_passed','')::boolean,false)
    ) and (
      coalesce(nullif(v_pending ->> 'target_cut_in_used','')::boolean,false)
      or coalesce(nullif(v_pending ->> 'target_cut_in_passed','')::boolean,false)
    ) then
      perform public.resolve_private_character_contact(p_room_id,v_pending);
      return public.get_private_turn_state_v2(p_room_id);
    end if;

    update public.room_match_states m
      set pending_action=v_pending,state_version=state_version+1,
          last_action_label=format('변장: %s가 자신의 컨택 캐릭터 대신 슬립 상태로 등장했고, 교체된 캐릭터는 덱 맨 아래로 이동했습니다.',coalesce(v_card ->> 'key','캐릭터'))
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'guard_contact_with_character' then
    if v_match.pending_action ->> 'type' <> 'character_contact_guard' or v_match.pending_action ->> 'target_user_id' <> v_user::text then raise exception '현재 컨택 가드를 선택할 차례가 아닙니다.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    select * into v_opponent_board from public.room_player_turn_boards b where b.room_id=p_room_id and b.user_id=v_user for update;
    select e.value into v_card from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) e(value)
      where e.value ->> 'instance_id'=v_id and e.value ->> 'card_type'='character';
    if v_card is null or v_id=v_match.pending_action ->> 'target_instance_id' then raise exception '가드할 캐릭터를 찾을 수 없습니다.'; end if;
    if coalesce((v_card ->> 'rested')::boolean,false) or coalesce(v_card ->> 'status','active')<>'active' then raise exception '액티브 상태의 캐릭터로 가드해 주세요.'; end if;
    IF NOT EXISTS(
      SELECT 1 FROM public.room_player_turn_boards ab
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(ab.field_cards,'[]'::jsonb)) a(value)
      WHERE ab.room_id=p_room_id AND ab.user_id=nullif(v_match.pending_action->>'attacker_user_id','')::uuid
        AND a.value->>'instance_id'=coalesce(v_match.pending_action->>'attacker_instance_id',v_match.pending_action->>'attacker_id')
        AND public.private_card_effect_has_keyword_v1(a.value,'bullet')
    ) AND EXISTS(
      SELECT 1 FROM jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) g(value)
      WHERE g.value->>'instance_id'<>coalesce(v_match.pending_action->>'target_instance_id','')
        AND public.private_card_effect_is_character_v1(g.value)
        AND public.private_card_effect_is_active_v1(g.value)
        AND public.private_card_effect_has_keyword_v1(g.value,'must_guard')
    ) AND NOT public.private_card_effect_has_keyword_v1(v_card,'must_guard') THEN
      RAISE EXCEPTION '가드할 수 있는 강제 가드 캐릭터가 있습니다. 해당 캐릭터로 가드해야 합니다.';
    END IF;
    select coalesce(jsonb_agg(case when e.value ->> 'instance_id'=v_id then e.value || jsonb_build_object('rested',true,'status','rested') else e.value end order by e.ordinality),'[]'::jsonb)
      into v_field_new from jsonb_array_elements(coalesce(v_opponent_board.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality);
    update public.room_player_turn_boards b set field_cards=v_field_new,updated_at=now() where b.room_id=p_room_id and b.user_id=v_user;
    v_pending := jsonb_set(v_match.pending_action,'{guarded_original_target_instance_id}',to_jsonb(v_match.pending_action ->> 'target_instance_id'));
    v_pending := jsonb_set(v_pending,'{target_instance_id}',to_jsonb(v_id));
    v_pending := jsonb_set(v_pending,'{target_ap}',to_jsonb(coalesce(nullif(v_card ->> 'ap','')::numeric,0)+coalesce(nullif(v_card ->> 'ap_bonus','')::numeric,0)));
    v_pending := jsonb_set(v_pending,'{type}',to_jsonb('character_contact'::text));
    v_pending := v_pending - 'attacker_cut_in_used' - 'target_cut_in_used' - 'attacker_cut_in_passed' - 'target_cut_in_passed' - 'cut_in_used';
    v_pending := v_pending || jsonb_build_object(
      'attacker_cut_in_used',false,
      'target_cut_in_used',false,
      'attacker_cut_in_passed',false,
      'target_cut_in_passed',false,
      'cut_in_used',false,
      'guarded_contact',true,
      'attacker_bonus',0,
      'target_bonus',0
    );
    
v_pending := jsonb_set(v_pending,'{cut_in_priority_user_id}',to_jsonb(
  CASE
    WHEN coalesce(nullif(v_pending ->> 'target_ap','')::numeric,0) + coalesce(nullif(v_pending ->> 'target_bonus','')::numeric,0)
       <= coalesce(nullif(v_pending ->> 'attacker_ap','')::numeric,0) + coalesce(nullif(v_pending ->> 'attacker_bonus','')::numeric,0)
    THEN v_pending ->> 'target_user_id'
    ELSE v_pending ->> 'attacker_user_id'
  END
));
v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(
  CASE
    WHEN coalesce(nullif(v_pending ->> 'target_ap','')::numeric,0) + coalesce(nullif(v_pending ->> 'target_bonus','')::numeric,0)
       <= coalesce(nullif(v_pending ->> 'attacker_ap','')::numeric,0) + coalesce(nullif(v_pending ->> 'attacker_bonus','')::numeric,0)
    THEN v_pending ->> 'target_user_id'
    ELSE v_pending ->> 'attacker_user_id'
  END
));
    update public.room_match_states m set pending_action=v_pending,state_version=state_version+1,last_action_label=format('수비자가 %s로 컨택을 가드했습니다. 해당 캐릭터는 슬립되었으며 컷인 선택으로 진행합니다.',coalesce(v_card ->> 'key','캐릭터')) where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'decline_contact_guard' then
    if v_match.pending_action ->> 'type' <> 'character_contact_guard' or v_match.pending_action ->> 'target_user_id' <> v_user::text then raise exception '현재 컨택 가드를 선택할 차례가 아닙니다.'; end if;
    IF NOT EXISTS(
      SELECT 1 FROM public.room_player_turn_boards ab
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(ab.field_cards,'[]'::jsonb)) a(value)
      WHERE ab.room_id=p_room_id AND ab.user_id=nullif(v_match.pending_action->>'attacker_user_id','')::uuid
        AND a.value->>'instance_id'=coalesce(v_match.pending_action->>'attacker_instance_id',v_match.pending_action->>'attacker_id')
        AND public.private_card_effect_has_keyword_v1(a.value,'bullet')
    ) AND EXISTS(
      SELECT 1 FROM public.room_player_turn_boards gb
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(gb.field_cards,'[]'::jsonb)) g(value)
      WHERE gb.room_id=p_room_id AND gb.user_id=v_user
        AND g.value->>'instance_id'<>coalesce(v_match.pending_action->>'target_instance_id','')
        AND public.private_card_effect_is_character_v1(g.value)
        AND public.private_card_effect_is_active_v1(g.value)
        AND public.private_card_effect_has_keyword_v1(g.value,'must_guard')
    ) THEN
      RAISE EXCEPTION '가드할 수 있는 강제 가드 캐릭터가 있으므로 가드를 거절할 수 없습니다.';
    END IF;
    v_pending := jsonb_set(v_match.pending_action,'{type}',to_jsonb('character_contact'::text));
    v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(v_user::text));
    
v_pending := jsonb_set(v_pending,'{cut_in_priority_user_id}',to_jsonb(
  CASE
    WHEN coalesce(nullif(v_pending ->> 'target_ap','')::numeric,0) + coalesce(nullif(v_pending ->> 'target_bonus','')::numeric,0)
       <= coalesce(nullif(v_pending ->> 'attacker_ap','')::numeric,0) + coalesce(nullif(v_pending ->> 'attacker_bonus','')::numeric,0)
    THEN v_pending ->> 'target_user_id'
    ELSE v_pending ->> 'attacker_user_id'
  END
));
v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(
  CASE
    WHEN coalesce(nullif(v_pending ->> 'target_ap','')::numeric,0) + coalesce(nullif(v_pending ->> 'target_bonus','')::numeric,0)
       <= coalesce(nullif(v_pending ->> 'attacker_ap','')::numeric,0) + coalesce(nullif(v_pending ->> 'attacker_bonus','')::numeric,0)
    THEN v_pending ->> 'target_user_id'
    ELSE v_pending ->> 'attacker_user_id'
  END
));
update public.room_match_states m set pending_action=v_pending,state_version=state_version+1,last_action_label='수비자가 가드하지 않았습니다. 이제 컷인 사용 여부를 선택합니다.' where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  
if p_action = 'contact_pass_cutin' then
  if v_match.pending_action is null
     or v_match.pending_action ->> 'type' is distinct from 'character_contact' then
    raise exception '컷인 선택 단계가 아닙니다.';
  end if;
  if v_match.pending_action ->> 'next_responder_user_id' is distinct from v_user::text then
    raise exception '현재 컷인 응답 순서가 아닙니다.';
  end if;
  v_pending := v_match.pending_action;

  if v_user::text = v_pending ->> 'target_user_id' then
    v_pending := jsonb_set(v_pending,'{target_cut_in_passed}','true'::jsonb);
    if coalesce(nullif(v_pending ->> 'attacker_cut_in_used','')::boolean,false)
       or coalesce(nullif(v_pending ->> 'attacker_cut_in_passed','')::boolean,false) then
      perform public.resolve_private_character_contact(p_room_id,v_pending);
      return public.get_private_turn_state_v2(p_room_id);
    end if;
    v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(v_pending ->> 'attacker_user_id'));
    update public.room_match_states m
      set pending_action=v_pending,state_version=state_version+1,
          last_action_label='수비자가 컷인을 패스했습니다. 이제 공격자가 컷인 사용 여부를 선택합니다.'
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  elsif v_user::text = v_pending ->> 'attacker_user_id' then
    v_pending := jsonb_set(v_pending,'{attacker_cut_in_passed}','true'::jsonb);
    if coalesce(nullif(v_pending ->> 'target_cut_in_used','')::boolean,false)
       or coalesce(nullif(v_pending ->> 'target_cut_in_passed','')::boolean,false) then
      perform public.resolve_private_character_contact(p_room_id,v_pending);
      return public.get_private_turn_state_v2(p_room_id);
    end if;
    v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(v_pending ->> 'target_user_id'));
    update public.room_match_states m
      set pending_action=v_pending,state_version=state_version+1,
          last_action_label='공격자가 컷인을 패스했습니다. 이제 수비자가 컷인 사용 여부를 선택합니다.'
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  else
    raise exception '컨택 참가자만 컷인 선택을 처리할 수 있습니다.';
  end if;
end if;

if p_action = 'contact_adjust_ap' then
    if v_match.pending_action is null
       or v_match.pending_action ->> 'type' is distinct from 'character_contact'
       or v_match.pending_action ->> 'next_responder_user_id' is distinct from v_user::text then
      raise exception '현재 컨택 응답 차례에서만 AP를 조정할 수 있습니다.';
    end if;
    v_amount := coalesce(nullif(p_payload ->> 'amount','')::integer, 0);
    if v_amount = 0 or abs(v_amount) > 100000 then
      raise exception 'AP 변화량은 1~100000 사이의 정수로 지정해 주세요.';
    end if;
    v_pending := v_match.pending_action;
    if v_user::text = v_pending ->> 'attacker_user_id' then
      v_bonus := coalesce(nullif(v_pending ->> 'attacker_bonus','')::integer, 0) + v_amount;
      if abs(v_bonus) > 1000000 then raise exception '컨택 AP 변경 총합이 허용 범위를 벗어났습니다.'; end if;
      v_pending := jsonb_set(v_pending, '{attacker_bonus}', to_jsonb(v_bonus), true);
    elsif v_user::text = v_pending ->> 'target_user_id' then
      v_bonus := coalesce(nullif(v_pending ->> 'target_bonus','')::integer, 0) + v_amount;
      if abs(v_bonus) > 1000000 then raise exception '컨택 AP 변경 총합이 허용 범위를 벗어났습니다.'; end if;
      v_pending := jsonb_set(v_pending, '{target_bonus}', to_jsonb(v_bonus), true);
    else
      raise exception '현재 컨택의 공격자 또는 수비자만 AP를 조정할 수 있습니다.';
    end if;
    update public.room_match_states m
      set pending_action = v_pending,
          state_version = state_version + 1,
          last_action_label = format('컨택 중 수동 AP 조정: 변화량 %s', v_amount)
      where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'contact_use_cutin' then
    if v_match.pending_action ->> 'type' <> 'character_contact' or v_match.pending_action ->> 'next_responder_user_id' <> v_user::text then raise exception '현재 컨택 응답 차례가 아닙니다.'; end if;
    if (
  (
    v_user::text = (v_match.pending_action ->> 'target_user_id')
    AND (
      COALESCE(NULLIF(v_match.pending_action ->> 'target_cut_in_used','')::boolean,false)
      OR COALESCE(NULLIF(v_match.pending_action ->> 'target_cut_in_passed','')::boolean,false)
    )
  )
  OR
  (
    v_user::text = (v_match.pending_action ->> 'attacker_user_id')
    AND (
      COALESCE(NULLIF(v_match.pending_action ->> 'attacker_cut_in_used','')::boolean,false)
      OR COALESCE(NULLIF(v_match.pending_action ->> 'attacker_cut_in_passed','')::boolean,false)
    )
  )
) then raise exception '이 컨택에서는 이미 컷인을 사용했습니다.'; end if;
    v_id := nullif(p_payload ->> 'instance_id','');
    select e.value into v_card from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id;
    if v_card is null then raise exception '손패에서 컷인 카드를 찾을 수 없습니다.'; end if;
    v_bonus := greatest(0,coalesce(nullif(v_card ->> 'cut_in_bonus','')::integer,0));
    -- B05007P: Mouri Detective Agency actions cannot be cut in for the rest of the activating turn.
    IF v_user IS DISTINCT FROM nullif(v_match.pending_action->>'attacker_user_id','')::uuid
       AND EXISTS (
         SELECT 1 FROM public.room_player_turn_boards lock_board
         WHERE lock_board.room_id=p_room_id
           AND lock_board.user_id=nullif(v_match.pending_action->>'attacker_user_id','')::uuid
           AND coalesce(lock_board.case_effect_uses->>'mouri_detective_cut_in_lock','')=v_match.turn_number::text
           AND EXISTS (
             SELECT 1 FROM jsonb_array_elements(coalesce(lock_board.field_cards,'[]'::jsonb)) attacker(value)
             WHERE attacker.value->>'instance_id'=coalesce(v_match.pending_action->>'attacker_instance_id',v_match.pending_action->>'attacker_id')
               AND public.private_card_effect_has_trait_v1(attacker.value,'毛利探偵事務所')
           )
       ) THEN
      RAISE EXCEPTION '모리 탐정 사무소 캐릭터의 행동에는 이번 턴 컷인을 사용할 수 없습니다.';
    END IF;

    -- PR278: partner-yellow adds 1000 AP, and draws one if used to support a Police character.
    IF public.private_card_effect_matches_id_v1(v_card, '["0940"]'::jsonb)
       AND public.private_card_effect_partner_color_v1(p_room_id, v_user) = 'yellow' THEN
      v_bonus := v_bonus + 1000;
      v_target_id := CASE
        WHEN v_user::text = v_match.pending_action ->> 'attacker_user_id'
          THEN coalesce(v_match.pending_action ->> 'attacker_instance_id', v_match.pending_action ->> 'attacker_id')
        ELSE coalesce(v_match.pending_action ->> 'target_instance_id', v_match.pending_action ->> 'target_id')
      END;
      v_cut_in_subject := NULL;
      SELECT e.value INTO v_cut_in_subject
      FROM public.room_player_turn_boards b
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards, '[]'::jsonb)) e(value)
      WHERE b.room_id = p_room_id AND b.user_id = v_user
        AND e.value ->> 'instance_id' = v_target_id
      LIMIT 1;
      IF v_cut_in_subject IS NOT NULL
         AND public.private_card_effect_is_character_v1(v_cut_in_subject)
         AND public.private_card_effect_has_trait_v1(v_cut_in_subject, '警察') THEN
        PERFORM public.draw_private_turn_card(p_room_id, v_user, 'hand');
      END IF;
    END IF;

    -- B10078 (internal 1134): AP +2000 only when its owner cuts in on a Police character during their own turn.
    IF public.private_card_effect_matches_id_v1(v_card, '["1134"]'::jsonb) THEN
      IF v_match.current_turn_user_id IS DISTINCT FROM v_user THEN
        RAISE EXCEPTION 'B10078 컷인은 자신의 턴 중에만 사용할 수 있습니다.';
      END IF;
      v_target_id := CASE
        WHEN v_user::text = v_match.pending_action ->> 'attacker_user_id'
          THEN coalesce(v_match.pending_action ->> 'attacker_instance_id', v_match.pending_action ->> 'attacker_id')
        ELSE coalesce(v_match.pending_action ->> 'target_instance_id', v_match.pending_action ->> 'target_id')
      END;
      v_cut_in_subject := NULL;
      SELECT e.value INTO v_cut_in_subject
      FROM public.room_player_turn_boards b
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards, '[]'::jsonb)) e(value)
      WHERE b.room_id = p_room_id AND b.user_id = v_user
        AND e.value ->> 'instance_id' = v_target_id
      LIMIT 1;
      IF v_cut_in_subject IS NULL
         OR NOT public.private_card_effect_is_character_v1(v_cut_in_subject)
         OR NOT public.private_card_effect_has_trait_v1(v_cut_in_subject, '警察') THEN
        RAISE EXCEPTION 'B10078 컷인은 특징 [경찰] 캐릭터에만 사용할 수 있습니다.';
      END IF;
      v_bonus := greatest(v_bonus, 2000);
    END IF;

    -- B11015: AP+1000 normally, AP+3000 against Kudo Shinichi during own turn.
    IF public.private_card_effect_matches_id_v1(v_card, '["1183"]'::jsonb) THEN
      IF v_match.current_turn_user_id IS DISTINCT FROM v_user THEN
        RAISE EXCEPTION 'B11015 컷인은 자신의 턴 중에만 사용할 수 있습니다.';
      END IF;
      v_target_id := CASE WHEN v_user::text=v_match.pending_action->>'attacker_user_id'
        THEN coalesce(v_match.pending_action->>'attacker_instance_id',v_match.pending_action->>'attacker_id')
        ELSE coalesce(v_match.pending_action->>'target_instance_id',v_match.pending_action->>'target_id') END;
      v_cut_in_subject:=NULL;
      SELECT e.value INTO v_cut_in_subject FROM public.room_player_turn_boards b
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
      WHERE b.room_id=p_room_id AND b.user_id=v_user AND e.value->>'instance_id'=v_target_id LIMIT 1;
      IF v_cut_in_subject IS NOT NULL AND public.private_card_effect_name_matches_v1(v_cut_in_subject,'工藤新一') THEN
        v_bonus:=greatest(v_bonus,3000);
      ELSE
        v_bonus:=greatest(v_bonus,1000);
      END IF;
    END IF;

    -- B10011: only cut in on Kudo Shinichi or Mouri Ran.
    IF public.private_card_effect_matches_id_v1(v_card, '["1073"]'::jsonb) THEN
      v_target_id := CASE WHEN v_user::text=v_match.pending_action->>'attacker_user_id'
        THEN coalesce(v_match.pending_action->>'attacker_instance_id',v_match.pending_action->>'attacker_id')
        ELSE coalesce(v_match.pending_action->>'target_instance_id',v_match.pending_action->>'target_id') END;
      v_cut_in_subject:=NULL;
      SELECT e.value INTO v_cut_in_subject FROM public.room_player_turn_boards b
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
      WHERE b.room_id=p_room_id AND b.user_id=v_user AND e.value->>'instance_id'=v_target_id LIMIT 1;
      IF v_cut_in_subject IS NULL OR NOT (
         public.private_card_effect_name_matches_v1(v_cut_in_subject,'工藤新一')
         OR public.private_card_effect_name_matches_v1(v_cut_in_subject,'毛利蘭')) THEN
        RAISE EXCEPTION 'B10011 컷인은 쿠도 신이치 또는 모리 란에 사용할 수 있습니다.';
      END IF;
      v_bonus:=greatest(v_bonus,2000);
    END IF;

    -- B05070 / internal 0570: partner red is required for AP+1000.
    -- The event-colour draw is applied only after the cut-in card leaves the hand.
    if public.private_card_effect_matches_id_v1(v_card,'["0570"]'::jsonb) then
      if public.private_card_effect_partner_color_v1(p_room_id,v_user)='red' then
        v_bonus:=greatest(v_bonus,1000);
      else
        v_bonus:=0;
      end if;
    end if;

    -- B09059P / internal 1001: it can be spent on the opponent turn, but has no effect then.
    if public.private_card_effect_matches_id_v1(v_card,'["1001"]'::jsonb) then
      if v_match.current_turn_user_id=v_user then
        v_bonus:=greatest(v_bonus,3000);
      else
        v_bonus:=0;
      end if;
    end if;

    -- b07003p: blue hand cards gain ap+1000 while an active copy is on the field.
    IF public.private_card_effect_color_v1(v_card)='blue'
       AND EXISTS (
         SELECT 1 FROM public.room_player_turn_boards b
         CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
         WHERE b.room_id=p_room_id AND b.user_id=v_user
           AND public.private_card_effect_matches_id_v1(e.value,'["0735"]'::jsonb)
           AND public.private_card_effect_is_active_v1(e.value)
       ) THEN
      v_bonus:=greatest(v_bonus,1000);
    END IF;

    -- B05095: during its owner's turn, each Police character on the owner's field adds 1000 AP.
    IF public.private_card_effect_matches_id_v1(v_card, '["0593"]'::jsonb)
       AND v_match.current_turn_user_id = v_user THEN
      SELECT count(*)::integer INTO v_count
      FROM jsonb_array_elements(coalesce(v_board.field_cards, '[]'::jsonb)) field_card(value)
      WHERE public.private_card_effect_is_character_v1(field_card.value)
        AND public.private_card_effect_has_trait_v1(field_card.value, '警察');
      v_bonus := v_bonus + 1000 * greatest(coalesce(v_count, 0), 0);
    END IF;
    IF upper(coalesce(v_card ->> 'key','')) IN ('PR158','PR164')
       OR EXISTS (
         SELECT 1
         FROM unnest(ARRAY[
           v_card ->> 'cardId', v_card ->> 'card_id', v_card ->> 'cardNum', v_card ->> 'card_num',
           v_card ->> 'databaseId', v_card ->> 'database_id', v_card ->> 'id',
           v_card #>> '{sourceData,cardId}', v_card #>> '{sourceData,card_id}',
           v_card #>> '{sourceData,cardNum}', v_card #>> '{sourceData,card_num}',
           v_card #>> '{sourceData,databaseId}', v_card #>> '{sourceData,database_id}',
           v_card #>> '{sourceData,id}'
         ]) AS cutin_ids(identifier)
         WHERE nullif(ltrim(regexp_replace(coalesce(cutin_ids.identifier,''), '[^0-9]', '', 'g'), '0'), '') = '627'
       )
    THEN
      SELECT count(*)::integer
         INTO v_count
       FROM jsonb_array_elements(coalesce(v_game.remove_cards, '[]'::jsonb)) AS removed(value)
       WHERE EXISTS (
         SELECT 1
         FROM unnest(ARRAY[
           removed.value ->> 'name',
           removed.value ->> 'nameKo',
           removed.value ->> 'name_ko',
           removed.value ->> 'originalName',
           removed.value ->> 'original_name',
           removed.value ->> 'translatedName',
           removed.value ->> 'translated_name',
           removed.value ->> 'cardName',
           removed.value ->> 'card_name',
           removed.value ->> 'title',
           removed.value #>> '{sourceData,name}',
           removed.value #>> '{sourceData,nameKo}',
           removed.value #>> '{sourceData,name_ko}',
           removed.value #>> '{sourceData,originalName}',
           removed.value #>> '{raw,name}',
           removed.value #>> '{raw,nameKo}'
         ]) AS card_names(value)
         WHERE lower(regexp_replace(coalesce(card_names.value,''), '[[:space:]]', '', 'g'))
           IN ('범인','犯人') OR public.private_card_effect_name_matches_v1(removed.value,'犯人')
       );
      v_bonus := CASE WHEN v_match.current_turn_user_id=v_user
        THEN 2000 * (greatest(coalesce(v_count,0),0) + 1) ELSE 0 END;
    END IF;
        select coalesce(jsonb_agg(e.value order by e.ordinality) filter(where e.value ->> 'instance_id'<>v_id),'[]'::jsonb) into v_hand_new
      from jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) with ordinality e(value,ordinality);
    IF public.private_card_effect_matches_id_v1(v_card,'["0249"]'::jsonb)
       AND (
         SELECT count(*) FROM public.room_player_turn_boards b
         CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) f(value)
         WHERE b.room_id=p_room_id AND b.user_id=v_user
           AND public.private_card_effect_is_character_v1(f.value)
       )<5 THEN
      UPDATE public.room_player_game_states g
        SET hand=v_hand_new,updated_at=now()
        WHERE g.room_id=p_room_id AND g.user_id=v_user;
      v_card:=v_card||jsonb_build_object(
        'rested',true,'status','rested','summoned_this_turn',true,
        'ap_bonus',0,'entry_method','cut_in'
      );
      UPDATE public.room_player_turn_boards b
        SET field_cards=coalesce(b.field_cards,'[]'::jsonb)||jsonb_build_array(v_card),updated_at=now()
        WHERE b.room_id=p_room_id AND b.user_id=v_user;
      PERFORM public.private_card_effect_start_event_v1(
        p_room_id,v_user,v_user,v_card,'character.entered_field',
        jsonb_build_object(
          'entry',jsonb_build_object(
            'method','cut_in','is_first_character_this_turn',false,
            'source',v_card,'controller_user_id',v_user::text
          ),
          'turn_number',v_match.turn_number
        ),NULL,false
      );
    ELSE
      update public.room_player_game_states g set hand=v_hand_new,
        remove_cards=coalesce(g.remove_cards,'[]'::jsonb)||jsonb_build_array(v_card),updated_at=now()
        where g.room_id=p_room_id and g.user_id=v_user;
      update public.room_player_turn_boards b set remove_count=remove_count+1,updated_at=now()
        where b.room_id=p_room_id and b.user_id=v_user;
    END IF;
    -- B05070 / internal 0570: draw one after moving the used cut-in card
    -- when the event has no colour other than red.
    if public.private_card_effect_matches_id_v1(v_card,'["0570"]'::jsonb)
       and public.private_card_effect_partner_color_v1(p_room_id,v_user)='red'
       and not coalesce((
         select d.event_has_non_red_color
         from public.room_player_decks d
         where d.room_id=p_room_id and d.user_id=v_user
       ),true) then
      perform public.draw_private_turn_card(p_room_id,v_user,'hand');
    end if;

    if v_user=(v_match.pending_action ->> 'attacker_user_id')::uuid then
      v_pending := jsonb_set(
        v_match.pending_action,
        '{attacker_bonus}',
        to_jsonb(coalesce(nullif(v_match.pending_action ->> 'attacker_bonus','')::integer,0) + v_bonus),
        true
      );
      v_pending := jsonb_set(v_pending,'{attacker_cut_in_used}','true'::jsonb);
    else
      v_pending := jsonb_set(
        v_match.pending_action,
        '{target_bonus}',
        to_jsonb(coalesce(nullif(v_match.pending_action ->> 'target_bonus','')::integer,0) + v_bonus),
        true
      );
      v_pending := jsonb_set(v_pending,'{target_cut_in_used}','true'::jsonb);
    end if;
    v_pending := jsonb_set(v_pending,'{cut_in_used}','true'::jsonb);

    IF public.private_card_effect_matches_id_v1(v_card,'["1176","1177"]'::jsonb) THEN
      SELECT e.value INTO v_attacker
      FROM public.room_player_turn_boards b
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
      WHERE b.room_id=p_room_id AND b.user_id=nullif(v_pending->>'attacker_user_id','')::uuid
        AND e.value->>'instance_id'=coalesce(v_pending->>'attacker_instance_id',v_pending->>'attacker_id') LIMIT 1;
      v_sotam_context:=jsonb_build_object(
        'contact',v_pending||jsonb_build_object('attacker_card',coalesce(v_attacker,'{}'::jsonb)),
        'resume_pending',v_pending,
        'resume_contact_after_effect',
          (coalesce(nullif(v_pending->>'attacker_cut_in_used','')::boolean,false) OR coalesce(nullif(v_pending->>'attacker_cut_in_passed','')::boolean,false))
          AND
          (coalesce(nullif(v_pending->>'target_cut_in_used','')::boolean,false) OR coalesce(nullif(v_pending->>'target_cut_in_passed','')::boolean,false))
      );
      PERFORM public.private_card_effect_start_event_v1(p_room_id,v_user,v_user,v_card,'character.contact_cutin_used',v_sotam_context,NULL,false);
      IF EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
        RETURN public.get_private_turn_state_v2(p_room_id);
      END IF;
    END IF;

if (coalesce(nullif(v_pending ->> 'attacker_cut_in_used','')::boolean,false)
      or coalesce(nullif(v_pending ->> 'attacker_cut_in_passed','')::boolean,false))
   and (coalesce(nullif(v_pending ->> 'target_cut_in_used','')::boolean,false)
      or coalesce(nullif(v_pending ->> 'target_cut_in_passed','')::boolean,false)) then
  perform public.resolve_private_character_contact(p_room_id,v_pending);
  return public.get_private_turn_state_v2(p_room_id);
end if;
if v_user::text = v_pending ->> 'target_user_id' then
  v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(v_pending ->> 'attacker_user_id'));
  update public.room_match_states m
    set pending_action=v_pending,state_version=state_version+1,
        last_action_label='수비자가 컷인을 사용했습니다. 이제 공격자가 컷인 사용 여부를 선택합니다.'
    where m.room_id=p_room_id;
else
  v_pending := jsonb_set(v_pending,'{next_responder_user_id}',to_jsonb(v_pending ->> 'target_user_id'));
  update public.room_match_states m
    set pending_action=v_pending,state_version=state_version+1,
        last_action_label='공격자가 컷인을 사용했습니다. 이제 수비자가 컷인 사용 여부를 선택합니다.'
    where m.room_id=p_room_id;
end if;
return public.get_private_turn_state_v2(p_room_id);

    perform public.resolve_private_character_contact(p_room_id,v_pending);
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  -- All other standard actions remain handled by the previously tested RPC. We wrap its return
  -- value so callers get display names/private remove list, and remember when a base action has
  -- occurred for the Next Hint restriction.
  if p_action not in ('begin_turn','play_character','partner_assist','partner_deduce','investigate','attack_character','attack_evidence','guard_with_character','decline_guard','end_turn','declare_solution','solve_case','culprits_crime','acknowledge_culprits_crime','rest_partner_manual','acknowledge_evidence_remove','cancel_next_hint') then
    raise exception '지원하지 않는 턴 행동입니다: %', p_action;
  end if;

  
  if p_action = 'acknowledge_culprits_crime' then
    if v_match.pending_action is null or v_match.pending_action ->> 'type' <> 'culprits_crime_reveal' then
      raise exception '확인할 범인들의 범행 증거 공개가 없습니다.';
    end if;
    v_shared_ids := coalesce(v_match.pending_action -> 'acknowledged_user_ids','[]'::jsonb);
    if exists (select 1 from jsonb_array_elements_text(v_shared_ids) acknowledged(user_id) where acknowledged.user_id=v_user::text) then
      raise exception '이미 범인들의 범행 증거 공개를 확인했습니다.';
    end if;
    v_shared_ids := v_shared_ids || jsonb_build_array(v_user::text);
    if jsonb_array_length(v_shared_ids)<2 then
      update public.room_match_states m
        set pending_action=jsonb_set(v_match.pending_action,'{acknowledged_user_ids}',v_shared_ids,true),
            state_version=state_version+1,
            last_action_label='한 플레이어가 범인들의 범행 증거를 확인했습니다. 다른 플레이어의 확인을 기다립니다.'
        where m.room_id=p_room_id;
      return public.get_private_turn_state_v2(p_room_id);
    end if;

    v_owner_id := nullif(v_match.pending_action ->> 'initiator_user_id','')::uuid;
    if v_owner_id is null or not exists (select 1 from public.room_players rp where rp.room_id=p_room_id and rp.user_id=v_owner_id) then
      raise exception '범인들의 범행 선언 플레이어를 찾을 수 없습니다.';
    end if;
    select * into v_game from public.room_player_game_states gs
      where gs.room_id=p_room_id and gs.user_id=v_owner_id for update;
    if not found then raise exception '범인들의 범행 선언 플레이어의 증거 데이터를 찾을 수 없습니다.'; end if;

    select count(*)::integer into v_culprit_count
    from jsonb_array_elements(coalesce(v_game.evidence_cards,'[]'::jsonb)) evidence(value)
    where exists (
      select 1 from jsonb_array_elements_text(
        case when jsonb_typeof(evidence.value -> 'traits')='array'
          then evidence.value -> 'traits' else '[]'::jsonb end
      ) trait(value)
      where lower(trim(trait.value))='범인'
         or (position('특징' in trait.value)>0 and position('범인' in trait.value)>0)
    );

    if v_culprit_count>=8 then
      delete from public.room_hand_reveals r where r.room_id=p_room_id;
      update public.room_match_states m set
        pending_action=null,game_over=true,winner_user_id=v_owner_id,winner_turn_number=m.turn_number,
        end_display_names=coalesce(m.end_display_names,(
          select jsonb_object_agg(rp.user_id::text,coalesce(nullif(rp.temporary_nickname,''),'플레이어 '||rp.seat::text))
          from public.room_players rp where rp.room_id=p_room_id
        )),
        state_version=state_version+1,
        last_action_label=format('범인들의 범행 성공! 특징 [범인] 증거 %s장으로 승리했습니다.',v_culprit_count)
      where m.room_id=p_room_id;
    else
      -- Rebuild the declarer's deck from the current remove pile after the failed check.
      select * into v_game
        from public.room_player_game_states gs
        where gs.room_id=p_room_id and gs.user_id=v_owner_id
        for update;
      if not found then raise exception '범인들의 범행 리프레시: 선언 플레이어의 카드 영역을 찾을 수 없습니다.'; end if;

      select coalesce(jsonb_agg(e.value order by random()),'[]'::jsonb)
        into v_deck_new
        from jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) e(value);
      update public.room_player_game_states gs
        set deck_order=coalesce(v_deck_new,'[]'::jsonb),
            remove_cards='[]'::jsonb,
            updated_at=now()
        where gs.room_id=p_room_id and gs.user_id=v_owner_id;
      update public.room_player_turn_boards b
        set remove_count=0,updated_at=now()
        where b.room_id=p_room_id and b.user_id=v_owner_id;

      -- Preserve the refresh side effect: the opponent receives the new top card as evidence.
      select rp.user_id into v_other_user
        from public.room_players rp
        where rp.room_id=p_room_id and rp.user_id<>v_owner_id
        limit 1;
      if v_other_user is not null then
        select * into v_opponent_game
          from public.room_player_game_states gs
          where gs.room_id=p_room_id and gs.user_id=v_other_user
          for update;
        if jsonb_array_length(coalesce(v_opponent_game.deck_order,'[]'::jsonb))>0 then
          v_card := v_opponent_game.deck_order -> 0;
          select coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.ordinality>1),'[]'::jsonb)
            into v_deck_new
            from jsonb_array_elements(v_opponent_game.deck_order) with ordinality e(value,ordinality);
          update public.room_player_game_states gs
            set deck_order=coalesce(v_deck_new,'[]'::jsonb),
                evidence_cards=coalesce(v_opponent_game.evidence_cards,'[]'::jsonb)||jsonb_build_array(v_card),
                updated_at=now()
            where gs.room_id=p_room_id and gs.user_id=v_other_user;
          update public.room_player_turn_boards b
            set evidence_count=jsonb_array_length(coalesce(v_opponent_game.evidence_cards,'[]'::jsonb))+1,
                updated_at=now()
            where b.room_id=p_room_id and b.user_id=v_other_user;
        end if;
      end if;

      update public.room_match_states m set
        pending_action=null,state_version=state_version+1,
        last_action_label=format('범인들의 범행 확인 결과 특징 [범인] 증거는 %s장으로 8장 미만입니다. 게임을 계속하며 리프레시했습니다.',v_culprit_count)
      where m.room_id=p_room_id;
    end if;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  if p_action = 'culprits_crime' then
    if v_match.current_turn_user_id is distinct from v_user then
      raise exception '범인들의 범행은 본인 턴에서만 선언할 수 있습니다.';
    end if;
    if coalesce(v_match.turn_step,'')<>'main' then raise exception '범인들의 범행은 메인 단계에서만 선언할 수 있습니다.'; end if;
    if coalesce(v_board.case_phase,'incident')<>'solution' then raise exception '해결편에서만 범인들의 범행을 선언할 수 있습니다.'; end if;
    if v_match.pending_action is not null then raise exception '진행 중인 응답을 먼저 완료해 주세요.'; end if;
    if coalesce(v_board.partner_rested,false) OR coalesce(v_board.partner_assist_used,false) then
      raise exception '파트너가 행동하기 전인 상태에서만 범인들의 범행을 선언할 수 있습니다.';
    end if;

    v_culprit_key := regexp_replace(coalesce(v_board.event_key,''),'[^0-9]','','g');
    if coalesce(v_board.event_rule_code,'')<>'culprits_1046'
       and coalesce(nullif(ltrim(v_culprit_key,'0'),''),'0')<>'1046' then
      raise exception '사건 카드 ID 1046을 선택한 플레이어만 사용할 수 있습니다.';
    end if;
    if jsonb_array_length(coalesce(v_game.evidence_cards,'[]'::jsonb))<8 then
      raise exception '범인들의 범행을 선언하려면 증거가 8장 이상 필요합니다. 현재 %장입니다.',
        jsonb_array_length(coalesce(v_game.evidence_cards,'[]'::jsonb));
    end if;

    v_remove_new := coalesce(v_game.remove_cards,'[]'::jsonb)||coalesce(v_game.deck_order,'[]'::jsonb);
    select coalesce(jsonb_agg(e.value||jsonb_build_object('face_up',true) order by e.ordinality),'[]'::jsonb)
      into v_evidence_cards
      from jsonb_array_elements(coalesce(v_game.evidence_cards,'[]'::jsonb)) with ordinality e(value,ordinality);

    update public.room_player_game_states gs
      set deck_order='[]'::jsonb,remove_cards=v_remove_new,evidence_cards=v_evidence_cards,updated_at=now()
      where gs.room_id=p_room_id and gs.user_id=v_user;
    update public.room_player_turn_boards b
      set remove_count=jsonb_array_length(coalesce(v_remove_new,'[]'::jsonb)),
          evidence_count=jsonb_array_length(coalesce(v_evidence_cards,'[]'::jsonb)),updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_user;

    update public.room_match_states m set
      pending_action=jsonb_build_object(
        'type','culprits_crime_reveal','initiator_user_id',v_user::text,
        'revealed_evidence_cards',v_evidence_cards,'acknowledged_user_ids','[]'::jsonb
      ),
      state_version=state_version+1,
      last_action_label=format('범인들의 범행 선언: 덱의 남은 카드 %s장을 리무브로 이동하고 증거 %s장을 모두 공개했습니다. 양쪽 플레이어가 특징 [범인] 수를 확인합니다.',
        jsonb_array_length(coalesce(v_game.deck_order,'[]'::jsonb)),jsonb_array_length(coalesce(v_evidence_cards,'[]'::jsonb)))
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

if p_action = 'begin_turn' then
    update public.room_player_turn_boards set base_action_done = false where room_id = p_room_id and user_id = v_user;
  end if;
  if p_action = 'attack_character' then
    raise exception '캐릭터 공격은 컨택 선언(declare_contact)부터 시작해야 합니다.';
  end if;
  if p_action = 'partner_assist' and coalesce(v_board.next_hint_pending,false) then raise exception '넥스트 힌트로 가져온 캐릭터를 먼저 등장시켜야 파트너 어시스트를 사용할 수 있습니다.'; end if;
  if p_action = 'solve_case' then
    v_culprit_key := regexp_replace(coalesce(v_board.event_key, ''), '[^0-9]', '', 'g');
    if coalesce(v_board.event_rule_code, '') = 'culprits_1046'
       or coalesce(nullif(ltrim(v_culprit_key, '0'), ''), '0') = '1046' then
      raise exception '1046 사건 카드는 일반 사건 해결을 사용할 수 없습니다. 범인들의 범행을 선언해 주세요.';
    end if;
    v_count := case
      when coalesce(v_board.event_rule_code, '') = 'conan_vs_kid_1261'
        or coalesce(nullif(ltrim(v_culprit_key, '0'), ''), '0') in ('1261','11098')
        then case when v_match.first_player_user_id=v_user then 8 else 7 end
      else case when v_match.first_player_user_id=v_user then 7 else 6 end
    end;
    if v_board.case_phase <> 'solution' then raise exception '내 보드가 해결편에 진입하지 않았습니다.'; end if;
    if v_board.evidence_count < v_count then raise exception '사건 해결에는 증거 %장이 필요합니다. 현재 %장입니다.',v_count,v_board.evidence_count; end if;
    if coalesce(v_board.partner_rested,false) or coalesce(v_board.partner_assist_used,false) then raise exception '사건 해결 선언에는 액티브 상태의 파트너가 필요합니다.'; end if;
    delete from public.room_hand_reveals r where r.room_id=p_room_id;
    update public.room_match_states m set
      game_over=true,
      winner_user_id=v_user,
      winner_turn_number=m.turn_number,
      end_display_names=coalesce(m.end_display_names, (select jsonb_object_agg(rp.user_id::text, coalesce(nullif(rp.temporary_nickname,''), '플레이어 ' || rp.seat::text)) from public.room_players rp where rp.room_id=p_room_id)),
      state_version=state_version+1,
      last_action_label='사건 해결 성공! 승리 선언이 완료되었습니다.'
    where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;
  if p_action = 'attack_evidence' then
    v_id := nullif(p_payload ->> 'attacker_instance_id','');
    select e.value into v_card from jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value) where e.value ->> 'instance_id'=v_id;
    if v_card is null then raise exception '공격할 캐릭터를 찾을 수 없습니다.'; end if;
    if coalesce((v_card ->> 'summoned_this_turn')::boolean,false) and coalesce((p_payload ->> 'allow_newly_played')::boolean,false) is not true then raise exception '이번 턴 등장한 캐릭터는 기본적으로 공격할 수 없습니다.'; end if;
  end if;
  if p_action = 'partner_assist' and jsonb_array_length(coalesce(v_board.field_cards,'[]'::jsonb)) < 0 then raise exception '파트너 어시스트 오류'; end if;
    if p_action = 'end_turn' and coalesce(v_board.next_hint_pending,false) then
    raise exception '넥스트 힌트로 가져온 캐릭터를 먼저 등장시켜야 턴을 종료할 수 있습니다.';
  end if;

    if p_action = 'cancel_next_hint' then
    if v_match.pending_action is not null then
      raise exception '진행 중인 응답을 먼저 완료해야 넥스트 힌트를 응급 취소할 수 있습니다.';
    end if;
    if not coalesce(v_board.next_hint_pending,false) then
      raise exception '취소할 넥스트 힌트가 없습니다.';
    end if;

    update public.room_player_turn_boards b
      set next_hint_pending=false, updated_at=now()
      where b.room_id=p_room_id and b.user_id=v_user;
    if not found then
      raise exception '넥스트 힌트 상태를 갱신하지 못했습니다.';
    end if;

    update public.room_match_states m
      set state_version=state_version+1,
          last_action_label='넥스트 힌트 응급 취소: 캐릭터 등장 의무를 해제했습니다. 가져온 파일 카드는 손패에 유지됩니다.'
      where m.room_id=p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

if p_action = 'rest_partner_manual' then
    if v_match.current_turn_user_id is distinct from v_user
       or coalesce(v_match.turn_step, '') <> 'main'
       or v_match.pending_action is not null then
      raise exception '파트너 슬립은 자신의 메인 단계에서만 처리할 수 있습니다.';
    end if;
    if nullif(trim(coalesce(v_board.partner_key, '')), '') is null then
      raise exception '슬립시킬 파트너 카드가 없습니다.';
    end if;
    if coalesce(v_board.partner_rested, false) or coalesce(v_board.partner_assist_used, false) then
      raise exception '파트너가 이미 슬립 상태이거나 이번 턴에 사용되었습니다.';
    end if;
    update public.room_player_turn_boards b
      set partner_rested = true, updated_at = now()
      where b.room_id = p_room_id and b.user_id = v_user;
    update public.room_match_states m
      set state_version = state_version + 1,
          last_action_label = '카드 효과 처리: 파트너를 슬립 상태로 만들었습니다.'
      where m.room_id = p_room_id;
    return public.get_private_turn_state_v2(p_room_id);
  end if;

  v_old_result := public.perform_private_turn_action(p_room_id, p_action, coalesce(p_payload, '{}'::jsonb));
  if p_action in ('play_character','partner_assist','partner_deduce','investigate','attack_character','attack_evidence') then
    update public.room_player_turn_boards set base_action_done = true where room_id = p_room_id and user_id = v_user;
  elsif p_action = 'end_turn' then
    update public.room_player_turn_boards set
      base_action_done = false,
      next_hint_pending = false,
      field_cards = coalesce((select jsonb_agg(e.value || jsonb_build_object('ap_bonus',0,'level_bonus',0) order by e.ordinality)
        from jsonb_array_elements(coalesce(room_player_turn_boards.field_cards,'[]'::jsonb)) with ordinality e(value,ordinality)), '[]'::jsonb),
      updated_at=now()
    where room_id = p_room_id and user_id = v_user;

    -- Manual level changes are temporary for the current turn, even when they
    -- were applied to a character on the opposing field.
    update public.room_player_turn_boards b
    set field_cards = coalesce((
      select jsonb_agg(
        case when coalesce(nullif(e.value->>'level_bonus','')::integer,0) <> 0
          then e.value || jsonb_build_object('level_bonus',0)
          else e.value
        end order by e.ordinality
      )
      from jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb))
        with ordinality e(value,ordinality)
    ),'[]'::jsonb),
    updated_at=now()
    where b.room_id=p_room_id
      and exists (
        select 1 from jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
        where coalesce(nullif(e.value->>'level_bonus','')::integer,0) <> 0
      );
  end if;
  return public.get_private_turn_state_v2(p_room_id);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.perform_private_turn_action_v2(p_room_id uuid, p_action text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
 v_user uuid:=auth.uid(); v_match public.room_match_states%rowtype; v_before_match public.room_match_states%rowtype;
 v_before_boards jsonb; v_before_board jsonb; v_new_board public.room_player_turn_boards%rowtype;
 v_before_pending jsonb; v_after_pending jsonb; v_before_evidence jsonb; v_after_evidence jsonb;
 v_result jsonb; v_source_card jsonb; v_old_card jsonb; v_new_card jsonb; v_old_evidence_card jsonb;
 v_owner uuid; v_instance_id text; v_first_entry boolean; v_turn integer; v_old_field jsonb;
 v_old_board jsonb; v_old_entry jsonb; v_current_field jsonb; v_current_remove jsonb; v_removed boolean;
 v_before_base_character_played boolean:=false; v_first_entry_already boolean:=false;
 v_pending_actor uuid; v_context jsonb; v_event_source_user uuid; v_case_card jsonb; v_case_started boolean;
 v_case_effect_id text; v_case_key text; v_case_internal_id text; v_case_name text; v_case_uses jsonb;
 v_evidence_owner uuid; v_trigger_owner uuid; v_disguise_id text; v_effect_definition jsonb; v_effect_started boolean; v_use_key text;
 v_old_action text:=p_action;
 v_skip_contact_action boolean:=false;
BEGIN
 IF v_user IS NULL THEN RAISE EXCEPTION '로그인이 필요합니다.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.room_players WHERE room_id=p_room_id AND user_id=v_user) THEN
   RAISE EXCEPTION '이 방의 참가자가 아닙니다.';
 END IF;

 IF p_action='solve_case' THEN
   SELECT * INTO v_match
   FROM public.room_match_states
   WHERE room_id=p_room_id
   FOR UPDATE;
   IF NOT FOUND OR v_match.phase<>'playing' OR v_match.game_over THEN
     RAISE EXCEPTION '진행 중인 게임에서만 사건을 해결할 수 있습니다.';
   END IF;
   IF v_match.current_turn_user_id IS DISTINCT FROM v_user
      OR coalesce(v_match.turn_step,'')<>'main' THEN
     RAISE EXCEPTION '자신의 메인 단계에서만 사건을 해결할 수 있습니다.';
   END IF;
   IF v_match.pending_action IS NOT NULL
      OR EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
     RAISE EXCEPTION '진행 중인 선택/응답을 먼저 완료해 주세요.';
   END IF;
   SELECT * INTO v_new_board
   FROM public.room_player_turn_boards
   WHERE room_id=p_room_id AND user_id=v_user
   FOR UPDATE;
   IF NOT FOUND THEN
     RAISE EXCEPTION '자신의 보드를 찾을 수 없습니다.';
   END IF;
   IF coalesce(v_new_board.case_phase,v_match.case_phase,'incident')<>'solution' THEN
     RAISE EXCEPTION '해결편에서만 사건을 해결할 수 있습니다.';
   END IF;
   IF coalesce(v_new_board.partner_rested,false) THEN
     RAISE EXCEPTION '파트너가 슬립 상태여서 사건 해결을 선언할 수 없습니다.';
   END IF;
   v_case_key:=upper(regexp_replace(coalesce(v_new_board.event_key,''),'[^A-Za-z0-9]','','g'));
   IF v_case_key IN ('B09107P','B09107','1046') OR coalesce(v_new_board.event_rule_code,'')='culprits_1046' THEN
     RAISE EXCEPTION '범인들의 범행은 일반 사건 해결 대신 사건 선언 효과를 발동해야 합니다.';
   END IF;
   IF v_case_key IN ('B11098','B11098P','1261')
      OR coalesce(v_new_board.event_rule_code,'')='conan_vs_kid_1261' THEN
     IF v_match.first_player_user_id=v_user THEN
       IF coalesce(v_new_board.evidence_count,0)<8 THEN
         RAISE EXCEPTION '이 사건의 해결에는 증거 8장이 필요합니다. 현재 %장입니다.',
           coalesce(v_new_board.evidence_count,0);
       END IF;
     ELSE
       IF coalesce(v_new_board.evidence_count,0)<7 THEN
         RAISE EXCEPTION '이 사건의 해결에는 증거 7장이 필요합니다. 현재 %장입니다.',
           coalesce(v_new_board.evidence_count,0);
       END IF;
     END IF;
   ELSE
     IF v_match.first_player_user_id=v_user THEN
       IF coalesce(v_new_board.evidence_count,0)<7 THEN
         RAISE EXCEPTION '사건 해결에는 증거 7장이 필요합니다. 현재 %장입니다.',
           coalesce(v_new_board.evidence_count,0);
       END IF;
     ELSE
       IF coalesce(v_new_board.evidence_count,0)<6 THEN
         RAISE EXCEPTION '사건 해결에는 증거 6장이 필요합니다. 현재 %장입니다.',
           coalesce(v_new_board.evidence_count,0);
       END IF;
     END IF;
   END IF;
   -- P081's case-solving ability has a partner sleep cost. Record that cost
   -- before marking the match as won, just like partner assist/deduction.
   UPDATE public.room_player_turn_boards
      SET partner_rested=true, updated_at=now()
    WHERE room_id=p_room_id AND user_id=v_user;

   UPDATE public.room_match_states
   SET game_over=true,
       winner_user_id=v_user,
       winner_turn_number=v_match.turn_number,
       last_action_label='사건 해결 성공! 파트너를 슬립시키고 승리 선언이 완료되었습니다.',
       state_version=state_version+1
   WHERE room_id=p_room_id;
   RETURN public.get_private_turn_state_v2(p_room_id);
 END IF;

 IF p_action='activate_case_effect' THEN
   SELECT * INTO v_match FROM public.room_match_states WHERE room_id=p_room_id FOR UPDATE;
   IF NOT FOUND OR v_match.phase<>'playing' OR v_match.game_over THEN RAISE EXCEPTION '진행 중인 게임에서만 사건 효과를 발동할 수 있습니다.'; END IF;
   IF v_match.current_turn_user_id IS DISTINCT FROM v_user OR v_match.turn_step<>'main' THEN
     RAISE EXCEPTION '자신의 메인 단계에서만 사건 효과를 발동할 수 있습니다.';
   END IF;
   IF v_match.pending_action IS NOT NULL OR EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
     RAISE EXCEPTION '먼저 진행 중인 선택/응답을 완료해 주세요.';
   END IF;
   SELECT * INTO v_new_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_user FOR UPDATE;
   IF coalesce(v_new_board.case_phase,'incident')<>'solution' THEN RAISE EXCEPTION '해결편에서만 사건 효과를 발동할 수 있습니다.'; END IF;
   v_case_key:=upper(regexp_replace(coalesce(v_new_board.event_key,''),'[^A-Za-z0-9]','','g'));
   IF v_case_key IN ('B10083P','1139','B10083') THEN
     v_case_internal_id:='1139';
     v_case_name:='돌아오지 않는 형사';
     v_case_effect_id:='card-1139-returning-detective-case-effect';
   ELSIF v_case_key IN ('B11098','B11098P','1261') THEN
     v_case_internal_id:='1261';
     v_case_name:='코난 VS 괴도 키드';
     v_case_effect_id:='card-1261-conan-vs-kid-case-effect';
   ELSIF v_case_key IN ('B07077P','B07077','0806') THEN
     v_case_internal_id:='0806';
     v_case_name:='흔들리는 마음';
     v_case_effect_id:='card-0806-case-solution-activated-flip-evidence-level-down';
   ELSIF v_case_key IN ('B09107P','B09107','1046') OR coalesce(v_new_board.event_rule_code,'')='culprits_1046' THEN
     v_case_internal_id:='1046';
     v_case_name:='범인들의 범행';
     v_case_effect_id:='card-1046-culprits-crime-case-effect';
   ELSIF v_case_key IN ('B06043P','B06043','0666') THEN
     v_case_internal_id:='0666'; v_case_name:='사랑과 추리의 검도 대회';
     v_case_effect_id:='card-0666-case-solution-flip-two-search-heiji-kazuha';
   ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
     v_case_internal_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
     v_case_effect_id:='card-1120-antique-tray-case-effect';
   ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_new_board.event_rule_code,'')='police_academy_1164' THEN
     v_case_internal_id:='1164'; v_case_name:='경찰학교의 목욕탕 청소';
     v_case_effect_id:='card-1164-police-academy-case-effect';
   ELSE
     RAISE EXCEPTION '이 사건 카드에는 아직 선언형 효과가 등록되어 있지 않습니다.';
   END IF;
   IF nullif(p_payload->>'effect_id','') IS NOT NULL AND p_payload->>'effect_id'<>v_case_effect_id THEN
     RAISE EXCEPTION '현재 사건 카드에 등록된 효과와 요청한 효과가 일치하지 않습니다.';
   END IF;
   v_case_uses:=coalesce(v_new_board.case_effect_uses,'{}'::jsonb);
   IF coalesce(v_case_uses->>v_case_effect_id,'')=v_match.turn_number::text THEN
     RAISE EXCEPTION '이 턴에는 이미 해당 사건 효과를 사용했습니다.';
   END IF;
   v_case_card:=jsonb_build_object(
     'instance_id','case:'||v_new_board.event_key,'key',v_new_board.event_key,
     'card_id',v_case_internal_id,'card_num',v_new_board.event_key,
     'database_id',v_new_board.event_key,'card_type','event','type','event','name',v_case_name
   );
   v_case_started:=public.private_card_effect_start_event_v1(
     p_room_id,v_user,v_user,v_case_card,'case.activated_ability',
     jsonb_build_object('turn_number',v_match.turn_number,'case_key',v_new_board.event_key),
     v_case_effect_id,true
   );
   IF NOT coalesce(v_case_started,false) THEN
     RAISE EXCEPTION '사건 효과 조건이 충족되지 않았거나 아직 발동 가능한 효과가 아닙니다.';
   END IF;
   UPDATE public.room_player_turn_boards
     SET case_effect_uses=jsonb_set(coalesce(case_effect_uses,'{}'::jsonb),ARRAY[v_case_effect_id],to_jsonb(v_match.turn_number::text),true),
         updated_at=now()
   WHERE room_id=p_room_id AND user_id=v_user;
   PERFORM public.private_card_effect_recalculate_continuous_v1(p_room_id);
   RETURN public.get_private_turn_state_v2(p_room_id);
 END IF;

 IF p_action='card_effect_continue' THEN
   PERFORM public.private_card_effect_continue_v1(p_room_id,coalesce(p_payload,'{}'::jsonb));
   PERFORM public.private_card_effect_recalculate_continuous_v1(p_room_id);
   RETURN public.get_private_turn_state_v2(p_room_id);
 END IF;

 IF p_action='activate_card_effect' THEN
   SELECT * INTO v_match FROM public.room_match_states WHERE room_id=p_room_id FOR UPDATE;
   IF NOT FOUND OR v_match.phase<>'playing' OR v_match.game_over THEN RAISE EXCEPTION '진행 중인 게임에서만 효과를 발동할 수 있습니다.'; END IF;
   -- Turn ownership is checked after the card effect timing is loaded.
   -- Turn-step eligibility is checked after the card effect timing is loaded.
   IF v_match.pending_action IS NOT NULL OR EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
     RAISE EXCEPTION '먼저 진행 중인 선택/응답을 완료해 주세요.';
   END IF;
   v_instance_id:=nullif(p_payload->>'source_instance_id','');
   SELECT * INTO v_new_board FROM public.room_player_turn_boards
     WHERE room_id=p_room_id AND user_id=v_user FOR UPDATE;
   SELECT e.value INTO v_source_card FROM public.room_player_turn_boards b
     CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
     WHERE b.room_id=p_room_id AND b.user_id=v_user AND e.value->>'instance_id'=v_instance_id LIMIT 1;
   IF v_source_card IS NULL AND v_new_board.partner_mr_card->>'instance_id'=v_instance_id THEN
     v_source_card:=v_new_board.partner_mr_card;
   END IF;
   IF v_source_card IS NULL THEN
     SELECT p.value INTO v_source_card
     FROM jsonb_array_elements(coalesce(v_new_board.partner_non_mr_cards,'[]'::jsonb)) p(value)
     WHERE p.value->>'instance_id'=v_instance_id
     LIMIT 1;
   END IF;
   IF v_source_card IS NULL THEN RAISE EXCEPTION '효과를 발동할 자신의 현장 또는 MR 파트너 카드를 찾을 수 없습니다.'; END IF;
    IF coalesce((v_source_card->>'dsl_original_abilities_disabled')::boolean,false) THEN
      RAISE EXCEPTION '원래 능력이 턴 종료 시까지 무효화된 캐릭터입니다.';
    END IF;
   SELECT d.value INTO v_effect_definition
   FROM public.private_card_effect_catalog_v1 c
   CROSS JOIN LATERAL jsonb_array_elements(coalesce(c.definitions,'[]'::jsonb)) d(value)
   WHERE c.catalog_id='main' AND d.value->>'effectId'=p_payload->>'effect_id'
     AND public.private_card_effect_matches_id_v1(v_source_card,coalesce(d.value->'cardIds','[]'::jsonb))
   LIMIT 1;
   IF v_effect_definition IS NULL THEN RAISE EXCEPTION '이 캐릭터에 등록된 효과를 찾을 수 없습니다.'; END IF;
   IF coalesce((v_effect_definition->>'requiresRestedOrStunnedSource')::boolean,false)
      AND NOT public.private_card_effect_source_is_rested_or_stunned_v1(v_source_card) THEN
     RAISE EXCEPTION '미야노 아츠시의 이 능력은 본인이 슬립 또는 스턴 상태일 때만 선언할 수 있습니다.';
   END IF;
   IF v_new_board.partner_mr_card->>'instance_id'=v_instance_id
      AND NOT coalesce((v_effect_definition->>'allowPartnerArea')::boolean,false) THEN
     RAISE EXCEPTION '이 능력은 MR 파트너 에이리어에서 발동할 수 없습니다.';
   END IF;
   IF EXISTS (
       SELECT 1 FROM jsonb_array_elements(coalesce(v_new_board.partner_non_mr_cards,'[]'::jsonb)) p(value)
       WHERE p.value->>'instance_id'=v_instance_id
     ) AND NOT coalesce((v_effect_definition->>'allowPartnerArea')::boolean,false) THEN
     RAISE EXCEPTION '이 능력은 파트너 에이리어에서 발동할 수 없습니다.';
   END IF;
 
IF NOT public.private_card_effect_is_active_v1(v_source_card)
   AND (
     coalesce((v_effect_definition->>'requiresActiveSource')::boolean,false)
     OR NOT (
       (
         (
           coalesce((v_effect_definition->>'allowRestedSource')::boolean,false)
           OR EXISTS (
             SELECT 1 FROM jsonb_array_elements(coalesce(v_effect_definition->'steps','[]'::jsonb)) step(value)
             WHERE step.value->>'op'='ready_source_character'
           )
         )
         AND (
           coalesce((v_source_card->>'rested')::boolean,false)
           OR lower(coalesce(v_source_card->>'status','')) IN ('rested','sleep','slumber','sleeping','슬립')
         )
         AND NOT (
           coalesce((v_source_card->>'stunned')::boolean,false)
           OR coalesce((v_source_card->>'stun')::boolean,false)
           OR coalesce((v_source_card->>'is_stunned')::boolean,false)
           OR lower(coalesce(v_source_card->>'status','')) IN ('stunned','stun','스턴')
         )
       )
       OR (
         coalesce((v_effect_definition->>'allowStunnedSource')::boolean,false)
         AND (
           coalesce((v_source_card->>'stunned')::boolean,false)
           OR coalesce((v_source_card->>'stun')::boolean,false)
           OR coalesce((v_source_card->>'is_stunned')::boolean,false)
           OR lower(coalesce(v_source_card->>'status','')) IN ('stunned','stun','스턴')
         )
       )
     )
   ) THEN
  RAISE EXCEPTION '이 카드 효과는 현재 캐릭터 상태에서 발동할 수 없습니다.';
END IF;
IF coalesce(v_effect_definition->>'activationTiming','') <> 'any' THEN
  IF v_match.current_turn_user_id IS DISTINCT FROM v_user THEN
    RAISE EXCEPTION '자신의 턴에만 이 능력을 발동할 수 있습니다.';
  END IF;
  IF coalesce(v_match.turn_step,'') NOT IN ('begin','file','main') THEN
    RAISE EXCEPTION '본인 턴 중 능력을 발동할 수 있는 단계가 아닙니다.';
  END IF;
END IF;

   v_use_key:=coalesce(p_payload->>'effect_id','')||':'||v_instance_id;
   SELECT * INTO v_new_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_user FOR UPDATE;
   IF coalesce((v_effect_definition->>'oncePerTurn')::boolean,false)
      AND coalesce(v_new_board.case_effect_uses->>v_use_key,'')=v_match.turn_number::text THEN
     RAISE EXCEPTION '이 턴에는 이미 해당 능력을 사용했습니다.';
   END IF;
   v_effect_started:=public.private_card_effect_start_event_v1(p_room_id,v_user,v_user,v_source_card,
     'character.activated_ability',jsonb_build_object('turn_number',v_match.turn_number),
     p_payload->>'effect_id',true);
   IF NOT coalesce(v_effect_started,false) THEN
     RAISE EXCEPTION '능력의 발동 조건을 충족하지 않습니다.';
   END IF;
   IF coalesce((v_effect_definition->>'oncePerTurn')::boolean,false) THEN
     UPDATE public.room_player_turn_boards
       SET case_effect_uses=jsonb_set(coalesce(case_effect_uses,'{}'::jsonb),ARRAY[v_use_key],to_jsonb(v_match.turn_number::text),true),
           updated_at=now()
     WHERE room_id=p_room_id AND user_id=v_user;
   END IF;
   PERFORM public.private_card_effect_recalculate_continuous_v1(p_room_id);
   RETURN public.get_private_turn_state_v2(p_room_id);
 END IF;

 SELECT * INTO v_before_match FROM public.room_match_states WHERE room_id=p_room_id FOR UPDATE;
 IF NOT FOUND OR v_before_match.phase<>'playing' OR v_before_match.game_over THEN
   RAISE EXCEPTION '진행 중인 게임이 아닙니다.';
 END IF;
 v_before_pending:=v_before_match.pending_action;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
     'user_id',b.user_id,'field_cards',coalesce(b.field_cards,'[]'::jsonb),'partner_mr_card',b.partner_mr_card,
     'case_phase',b.case_phase,'event_key',b.event_key,'event_rule_code',b.event_rule_code,'file_count',b.file_count,'next_hint_pending',b.next_hint_pending
   ) ORDER BY b.seat),'[]'::jsonb) INTO v_before_boards
 FROM public.room_player_turn_boards b WHERE b.room_id=p_room_id;
 SELECT coalesce(jsonb_agg(jsonb_build_object('user_id',gs.user_id,'evidence_cards',coalesce(gs.evidence_cards,'[]'::jsonb))),'[]'::jsonb)
   INTO v_before_evidence FROM public.room_player_game_states gs WHERE gs.room_id=p_room_id;
 v_turn:=v_before_match.turn_number;
 SELECT coalesce(base_character_played_this_turn,false), first_character_entered_this_turn IS NOT NULL
   INTO v_before_base_character_played, v_first_entry_already
   FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_user;

 
IF p_action='declare_contact' THEN
  v_instance_id:=coalesce(
    nullif(p_payload->>'attacker_instance_id',''),
    nullif(p_payload->>'attacker_id',''),
    nullif(p_payload->>'source_instance_id',''),
    nullif(p_payload->>'instance_id','')
  );
  v_source_card:=NULL;
  SELECT e.value INTO v_source_card
  FROM public.room_player_turn_boards b
  CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
  WHERE b.room_id=p_room_id AND b.user_id=v_user
    AND e.value->>'instance_id'=v_instance_id
  LIMIT 1;

  IF v_source_card IS NOT NULL AND EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
      coalesce(v_source_card->'dsl_keywords','[]'::jsonb)
      || coalesce(v_source_card->'dsl_continuous_keywords','[]'::jsonb)
    ) k(value)
    WHERE lower(coalesce(k.value->>'keyword',k.value#>>'{}',''))
      IN ('charge_case','돌격[사건]','돌격［사건］','突撃[事件]','突撃［事件］')
  ) THEN
    RAISE EXCEPTION '돌격[사건] 상태의 캐릭터는 캐릭터를 대상으로 컨택할 수 없습니다.';
  END IF;

  v_owner:=nullif(p_payload->>'target_user_id','')::uuid;
  v_disguise_id:=coalesce(nullif(p_payload->>'target_instance_id',''),nullif(p_payload->>'target_id',''));
  v_old_card:=NULL;
  IF v_owner IS NOT NULL AND v_disguise_id IS NOT NULL THEN
    SELECT e.value INTO v_old_card
    FROM public.room_player_turn_boards b
    CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
    WHERE b.room_id=p_room_id AND b.user_id=v_owner
      AND e.value->>'instance_id'=v_disguise_id
    LIMIT 1;
  END IF;

  IF v_source_card IS NOT NULL
     AND public.private_card_effect_matches_id_v1(v_source_card,'["0938"]'::jsonb)
     AND v_old_card IS NOT NULL
     AND public.private_card_effect_is_active_v1(v_old_card) THEN
    IF public.private_card_effect_level_v1(v_old_card)<7 THEN
      RAISE EXCEPTION 'D11007은 레벨 7 이상 액티브 캐릭터만 액티브 대상 컨택으로 지정할 수 있습니다.';
    END IF;
    p_payload:=jsonb_set(coalesce(p_payload,'{}'::jsonb),'{allow_active_target}','true'::jsonb,true);
  END IF;
END IF;


IF p_action='guard_contact_with_character'
   AND coalesce(v_before_pending->>'type','')='character_contact_guard' THEN
   IF EXISTS (
     SELECT 1
     FROM public.room_player_turn_boards b
     CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) a(value)
     CROSS JOIN LATERAL jsonb_array_elements(
       coalesce(a.value->'dsl_keywords','[]'::jsonb)
       || coalesce(a.value->'dsl_continuous_keywords','[]'::jsonb)
     ) k(value)
     WHERE b.room_id=p_room_id
       AND b.user_id=nullif(v_before_pending->>'attacker_user_id','')::uuid
       AND a.value->>'instance_id'=v_before_pending->>'attacker_instance_id'
       AND lower(coalesce(k.value->>'keyword',k.value#>>'{}','')) IN ('bullet','브렛','ブレット')
   ) THEN
     RAISE EXCEPTION '브렛을 가진 캐릭터의 액션은 가드할 수 없습니다.';
   END IF;
END IF;

 IF p_action='contact_use_cutin' THEN
   PERFORM public.private_card_effect_prepare_miyano_cutin_v1(p_room_id,v_user,coalesce(p_payload,'{}'::jsonb));
 END IF;
 v_result:=public.perform_private_turn_action_v2_legacy(p_room_id,p_action,coalesce(p_payload,'{}'::jsonb));
 IF p_action='contact_use_cutin' THEN
   SELECT coalesce(last_action_label,'')='소년탐정단 컷인으로 컨택 대상 캐릭터가 리무브되어 컨택이 종료되었습니다.'
     INTO v_skip_contact_action
   FROM public.room_match_states WHERE room_id=p_room_id;
 END IF;

 IF p_action='declare_contact' THEN
   SELECT pending_action INTO v_after_pending FROM public.room_match_states WHERE room_id=p_room_id;
   IF coalesce(v_after_pending->>'type','')='character_contact_guard' THEN
     SELECT e.value INTO v_source_card
     FROM public.room_player_turn_boards b
     CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
     WHERE b.room_id=p_room_id
       AND b.user_id=nullif(v_after_pending->>'attacker_user_id','')::uuid
       AND e.value->>'instance_id'=v_after_pending->>'attacker_instance_id'
     LIMIT 1;
     IF v_source_card IS NOT NULL AND EXISTS (
       SELECT 1 FROM jsonb_array_elements(
         coalesce(v_source_card->'dsl_keywords','[]'::jsonb)
         || coalesce(v_source_card->'dsl_continuous_keywords','[]'::jsonb)
       ) k(value)
       WHERE lower(coalesce(k.value->>'keyword',k.value#>>'{}','')) IN ('bullet','브렛','ブレット')
     ) THEN
       v_after_pending:=jsonb_set(v_after_pending,'{type}',to_jsonb('character_contact'::text));
       v_after_pending:=v_after_pending||jsonb_build_object(
         'cut_in_priority_user_id',
         CASE WHEN coalesce(nullif(v_after_pending->>'target_ap','')::numeric,0)+coalesce(nullif(v_after_pending->>'target_bonus','')::numeric,0)
                 <=coalesce(nullif(v_after_pending->>'attacker_ap','')::numeric,0)+coalesce(nullif(v_after_pending->>'attacker_bonus','')::numeric,0)
           THEN v_after_pending->>'target_user_id' ELSE v_after_pending->>'attacker_user_id' END,
         'next_responder_user_id',
         CASE WHEN coalesce(nullif(v_after_pending->>'target_ap','')::numeric,0)+coalesce(nullif(v_after_pending->>'target_bonus','')::numeric,0)
                 <=coalesce(nullif(v_after_pending->>'attacker_ap','')::numeric,0)+coalesce(nullif(v_after_pending->>'attacker_bonus','')::numeric,0)
           THEN v_after_pending->>'target_user_id' ELSE v_after_pending->>'attacker_user_id' END,
         'attacker_cut_in_used',false,'target_cut_in_used',false,
         'attacker_cut_in_passed',false,'target_cut_in_passed',false,
         'cut_in_used',false,'guarded_contact',false
       );
       UPDATE public.room_match_states
       SET pending_action=v_after_pending,state_version=state_version+1,
           last_action_label=format('브렛: %s의 액션은 가드할 수 없습니다. 컷인 선택으로 진행합니다.',
             coalesce(v_source_card->>'name',v_source_card->>'key','캐릭터'))
       WHERE room_id=p_room_id;
     END IF;
   END IF;
 END IF;


 IF p_action='declare_contact'
    AND v_before_match.current_turn_user_id=v_user
    AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   SELECT pending_action INTO v_after_pending FROM public.room_match_states WHERE room_id=p_room_id;
   IF v_after_pending->>'type'='character_contact'
      AND nullif(v_after_pending->>'attacker_user_id','')::uuid=v_user THEN
     v_instance_id:=coalesce(v_after_pending->>'attacker_instance_id',v_after_pending->>'attacker_id');
     v_owner:=nullif(v_after_pending->>'target_user_id','')::uuid;
     v_disguise_id:=nullif(v_after_pending->>'target_instance_id','');
     SELECT e.value INTO v_source_card
       FROM public.room_player_turn_boards b CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
       WHERE b.room_id=p_room_id AND b.user_id=v_user AND e.value->>'instance_id'=v_instance_id LIMIT 1;
     IF v_source_card IS NOT NULL AND public.private_card_effect_matches_id_v1(v_source_card,'["0938"]'::jsonb) THEN
       SELECT e.value INTO v_old_card
         FROM public.room_player_turn_boards b CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
         WHERE b.room_id=p_room_id AND b.user_id=v_owner AND e.value->>'instance_id'=v_disguise_id LIMIT 1;
       v_use_key:='card-0938-contact-start-discard-for-ap-3000:'||v_instance_id;
       SELECT * INTO v_new_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_user FOR UPDATE;
       IF v_old_card IS NOT NULL
          AND coalesce(v_new_board.case_effect_uses->>v_use_key,'')<>v_before_match.turn_number::text
          AND coalesce(v_before_match.current_turn_user_id,v_user)=v_user THEN
         v_context:=jsonb_build_object(
           'turn_number',v_before_match.turn_number,
           'resume_pending',v_after_pending,
           'contact',jsonb_build_object(
             'source_ap',coalesce(nullif(v_source_card->>'ap','')::numeric,0)+coalesce(nullif(v_source_card->>'ap_bonus','')::numeric,0),
             'target_ap',coalesce(nullif(v_old_card->>'ap','')::numeric,0)+coalesce(nullif(v_old_card->>'ap_bonus','')::numeric,0)
           )
         );
         IF (v_context#>>'{contact,target_ap}')::numeric>(v_context#>>'{contact,source_ap}')::numeric THEN
           PERFORM public.private_card_effect_start_event_v1(p_room_id,v_user,v_user,v_source_card,
             'character.contact_started',v_context,'card-0938-contact-start-discard-for-ap-3000',true);
           UPDATE public.room_player_turn_boards
             SET case_effect_uses=jsonb_set(coalesce(case_effect_uses,'{}'::jsonb),ARRAY[v_use_key],to_jsonb(v_before_match.turn_number::text),true),
                 updated_at=now()
           WHERE room_id=p_room_id AND user_id=v_user;
         END IF;
       END IF;
     END IF;
   END IF;
 END IF;

 IF p_action='declare_contact'
    AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   SELECT pending_action INTO v_after_pending FROM public.room_match_states WHERE room_id=p_room_id;
   IF v_after_pending->>'type'='character_contact'
      AND nullif(v_after_pending->>'attacker_user_id','')::uuid=v_user THEN
     v_instance_id:=coalesce(v_after_pending->>'attacker_instance_id',v_after_pending->>'attacker_id');
     SELECT e.value INTO v_source_card
       FROM public.room_player_turn_boards b
       CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
       WHERE b.room_id=p_room_id AND b.user_id=v_user AND e.value->>'instance_id'=v_instance_id LIMIT 1;
     IF v_source_card IS NOT NULL THEN
       PERFORM public.private_card_effect_start_event_v1(
         p_room_id,v_user,v_user,v_source_card,'character.contact_started',
         jsonb_build_object('turn_number',v_turn,'contact',v_after_pending),NULL,false
       );
     END IF;
   END IF;
 END IF;

 IF p_action='contact_use_disguise'
    AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   SELECT pending_action INTO v_after_pending FROM public.room_match_states WHERE room_id=p_room_id;
   v_disguise_id:=nullif(p_payload->>'instance_id','');
   SELECT e.value INTO v_source_card
   FROM public.room_player_turn_boards b
   CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
   WHERE b.room_id=p_room_id AND b.user_id=v_user AND e.value->>'instance_id'=v_disguise_id LIMIT 1;
   IF v_source_card IS NOT NULL AND v_after_pending->>'type'='character_contact' THEN
     PERFORM public.private_card_effect_start_event_v1(
       p_room_id,v_user,v_user,v_source_card,'character.disguised',
       jsonb_build_object('turn_number',v_turn,'resume_pending',v_after_pending,
         'contact',v_after_pending,'disguised_instance_id',v_disguise_id),NULL,false
     );
   END IF;
 END IF;

 IF p_action='begin_turn' THEN
   UPDATE public.room_player_turn_boards SET first_character_entered_this_turn=NULL, updated_at=now()
   WHERE room_id=p_room_id AND user_id=v_user;
   UPDATE public.room_player_turn_boards b SET
     field_cards=coalesce((SELECT jsonb_agg(CASE WHEN coalesce(nullif(e.value->>'dsl_temporary_level_bonus','')::numeric,0)<>0
       THEN e.value||jsonb_build_object('level_bonus',
         coalesce(nullif(e.value->>'level_bonus','')::numeric,0)-coalesce(nullif(e.value->>'dsl_temporary_level_bonus','')::numeric,0),
         'dsl_temporary_level_bonus',0)
       ELSE e.value END ORDER BY e.ordinality)
       FROM jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)),'[]'::jsonb),
     partner_mr_card=CASE WHEN b.partner_mr_card IS NULL THEN NULL
       WHEN coalesce(nullif(b.partner_mr_card->>'dsl_temporary_level_bonus','')::numeric,0)<>0
       THEN b.partner_mr_card||jsonb_build_object('level_bonus',
         coalesce(nullif(b.partner_mr_card->>'level_bonus','')::numeric,0)-coalesce(nullif(b.partner_mr_card->>'dsl_temporary_level_bonus','')::numeric,0),
         'dsl_temporary_level_bonus',0)
       ELSE b.partner_mr_card END,
     updated_at=now()
   WHERE b.room_id=p_room_id;
 END IF;

 IF p_action='declare_solution'
    AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   SELECT value INTO v_before_board FROM jsonb_array_elements(coalesce(v_before_boards,'[]'::jsonb))
     WHERE value->>'user_id'=v_user::text LIMIT 1;
   SELECT * INTO v_new_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_user;
   IF coalesce(v_before_board->>'case_phase','incident')<>'solution'
      AND coalesce(v_new_board.case_phase,'incident')='solution' THEN
     v_case_key:=upper(regexp_replace(coalesce(v_new_board.event_key,''),'[^A-Za-z0-9]','','g'));
     IF v_case_key IN ('B10083P','1139','B10083') THEN
       v_case_internal_id:='1139'; v_case_name:='돌아오지 않는 형사';
     ELSIF v_case_key IN ('B11098','B11098P','1261') THEN
       v_case_internal_id:='1261'; v_case_name:='코난 VS 괴도 키드';
     ELSIF v_case_key IN ('B07077P','B07077','0806') THEN
       v_case_internal_id:='0806'; v_case_name:='흔들리는 마음';
     ELSIF v_case_key IN ('B06043P','B06043','0666') THEN
       v_case_internal_id:='0666'; v_case_name:='사랑과 추리의 검도 대회';
     ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
       v_case_internal_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
     ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_new_board.event_rule_code,'')='police_academy_1164' THEN
       v_case_internal_id:='1164'; v_case_name:='경찰학교의 목욕탕 청소';
     ELSE
       v_case_internal_id:=NULL;
     END IF;
     IF v_case_internal_id IS NOT NULL THEN
       v_case_card:=jsonb_build_object(
         'instance_id','case:'||v_new_board.event_key,'key',v_new_board.event_key,
         'card_id',v_case_internal_id,'card_num',v_new_board.event_key,
         'database_id',v_new_board.event_key,'card_type','event','type','event','name',v_case_name
       );
       PERFORM public.private_card_effect_start_event_v1(
         p_room_id,v_user,v_user,v_case_card,'case.solution_entered',
         jsonb_build_object('turn_number',v_turn,'case_key',v_new_board.event_key),NULL,false
       );
     END IF;
   END IF;
 END IF;

 IF p_action IN ('play_character','next_hint') THEN
   v_instance_id:=nullif(p_payload->>'instance_id','');
   SELECT e.value INTO v_source_card FROM public.room_player_turn_boards b
     CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
     WHERE b.room_id=p_room_id AND b.user_id=v_user AND e.value->>'instance_id'=v_instance_id LIMIT 1;
   IF v_source_card IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
     SELECT value INTO v_before_board FROM jsonb_array_elements(v_before_boards) WHERE value->>'user_id'=v_user::text LIMIT 1;
     v_old_field:=coalesce(v_before_board->'field_cards','[]'::jsonb);
     v_first_entry:=NOT v_first_entry_already;
     IF v_first_entry THEN
       UPDATE public.room_player_turn_boards SET first_character_entered_this_turn=v_instance_id,updated_at=now()
       WHERE room_id=p_room_id AND user_id=v_user AND first_character_entered_this_turn IS NULL;
     END IF;
     v_context:=jsonb_build_object('entry',jsonb_build_object(
       'method',CASE WHEN p_action='next_hint' THEN 'next_hint' ELSE 'manual' END,
       'is_first_character_this_turn',v_first_entry,'source',v_source_card,
       'controller_user_id',v_user::text),
       'turn_number',v_turn);
     PERFORM public.private_card_effect_start_event_v1(p_room_id,v_user,v_user,v_source_card,
       'character.entered_field',v_context,NULL,false);
   END IF;
 END IF;

 IF p_action='play_event' AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   v_instance_id:=nullif(p_payload->>'instance_id','');
   SELECT e.value INTO v_source_card FROM public.room_player_turn_boards b
     CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
     WHERE b.room_id=p_room_id AND b.user_id=v_user
       AND e.value->>'instance_id'=v_instance_id AND lower(coalesce(e.value->>'card_type',''))='event' LIMIT 1;
   IF v_source_card IS NOT NULL THEN
     PERFORM public.private_card_effect_start_event_v1(p_room_id,v_user,v_user,v_source_card,
       'event.played',jsonb_build_object(
         'entry',jsonb_build_object('method',CASE WHEN coalesce((
           SELECT (snapshot.value->>'next_hint_pending')::boolean
           FROM jsonb_array_elements(coalesce(v_before_boards,'[]'::jsonb)) snapshot(value)
           WHERE snapshot.value->>'user_id'=v_user::text LIMIT 1
         ),false) THEN 'next_hint' ELSE 'event_play' END),
         'turn_number',v_turn
       ),NULL,false);
   END IF;
 END IF;

 IF p_action IN ('investigate','attack_character','attack_evidence','declare_contact') THEN
   IF NOT EXISTS(SELECT 1 FROM public.room_match_states WHERE room_id=p_room_id AND pending_action IS NOT NULL)
      AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
     v_instance_id:=coalesce(nullif(p_payload->>'instance_id',''),nullif(p_payload->>'attacker_instance_id',''));
     IF v_instance_id IS NOT NULL THEN
       SELECT e.value INTO v_source_card FROM public.room_player_turn_boards b
         CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
         WHERE b.room_id=p_room_id AND b.user_id=v_user AND e.value->>'instance_id'=v_instance_id LIMIT 1;
       IF v_source_card IS NOT NULL THEN
         PERFORM public.private_card_effect_start_event_v1(p_room_id,v_user,v_user,v_source_card,
           'character.acted',jsonb_build_object('turn_number',v_turn,'entry',jsonb_build_object('action_type',p_action)),NULL,false);
       END IF;
     END IF;
   END IF;
 END IF;

 IF p_action IN ('pass_mislead','resolve_mislead') AND v_before_pending->>'type'='mislead_response'
    AND NOT EXISTS(SELECT 1 FROM public.room_match_states WHERE room_id=p_room_id AND pending_action IS NOT NULL)
    AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   v_event_source_user:=nullif(v_before_pending->>'investigator_user_id','')::uuid;
   v_instance_id:=v_before_pending->>'investigator_instance_id';
   IF v_event_source_user IS NOT NULL AND v_instance_id IS NOT NULL THEN
     SELECT e.value INTO v_source_card FROM public.room_player_turn_boards b
       CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
       WHERE b.room_id=p_room_id AND b.user_id=v_event_source_user AND e.value->>'instance_id'=v_instance_id LIMIT 1;
     IF v_source_card IS NOT NULL THEN
       PERFORM public.private_card_effect_start_event_v1(p_room_id,v_event_source_user,v_event_source_user,v_source_card,
         'character.acted',jsonb_build_object('turn_number',v_turn,'entry',jsonb_build_object('action_type',p_action)),NULL,false);
     END IF;
   END IF;
 END IF;

 IF p_action IN ('contact_pass_cutin','contact_use_cutin','contact_use_disguise','resolve_character_contact')
    AND NOT v_skip_contact_action
    AND v_before_pending IS NOT NULL
    AND v_before_pending->>'type' IN ('character_contact','character_contact_guard')
    AND NOT EXISTS(SELECT 1 FROM public.room_match_states WHERE room_id=p_room_id AND pending_action IS NOT NULL)
    AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   v_event_source_user:=nullif(v_before_pending->>'attacker_user_id','')::uuid;
   v_instance_id:=coalesce(v_before_pending->>'attacker_instance_id',v_before_pending->>'attacker_id');
   v_owner:=nullif(v_before_pending->>'target_user_id','')::uuid;
   v_disguise_id:=nullif(v_before_pending->>'target_instance_id','');
   IF v_event_source_user IS NOT NULL AND v_owner IS NOT NULL AND v_instance_id IS NOT NULL AND v_disguise_id IS NOT NULL THEN
     SELECT e.value INTO v_source_card FROM public.room_player_turn_boards b
       CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
       WHERE b.room_id=p_room_id AND b.user_id=v_event_source_user AND e.value->>'instance_id'=v_instance_id LIMIT 1;
     IF v_source_card IS NULL THEN
       SELECT e.value INTO v_source_card FROM jsonb_array_elements(coalesce(
         (SELECT value->'field_cards' FROM jsonb_array_elements(coalesce(v_before_boards,'[]'::jsonb))
          WHERE value->>'user_id'=v_event_source_user::text LIMIT 1),'[]'::jsonb)) e(value)
       WHERE e.value->>'instance_id'=v_instance_id LIMIT 1;
     END IF;
     SELECT coalesce(field_cards,'[]'::jsonb) INTO v_current_field FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_owner;
     SELECT coalesce(remove_cards,'[]'::jsonb) INTO v_current_remove FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=v_owner;
     IF v_source_card IS NOT NULL
        AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(v_current_field,'[]'::jsonb)) e(value) WHERE e.value->>'instance_id'=v_disguise_id)
        AND (EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(v_current_remove,'[]'::jsonb)) e(value) WHERE e.value->>'instance_id'=v_disguise_id) OR EXISTS(SELECT 1 FROM public.room_player_turn_boards pb WHERE pb.room_id=p_room_id AND pb.user_id=v_owner AND pb.partner_mr_card->>'instance_id'=v_disguise_id)) THEN
       PERFORM public.private_card_effect_start_event_v1(
         p_room_id,v_event_source_user,v_event_source_user,v_source_card,'character.contact_removed_opponent',
         jsonb_build_object('turn_number',v_turn,'target_card_id',v_disguise_id),NULL,false
       );
     END IF;
   END IF;
 END IF;

 IF p_action IN ('contact_pass_cutin','contact_use_cutin','contact_use_disguise','resolve_character_contact')
    AND NOT v_skip_contact_action
    AND v_before_pending IS NOT NULL
    AND v_before_pending->>'type' IN ('character_contact','character_contact_guard')
    AND NOT EXISTS(SELECT 1 FROM public.room_match_states WHERE room_id=p_room_id AND pending_action IS NOT NULL)
    AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   v_event_source_user:=nullif(v_before_pending->>'attacker_user_id','')::uuid;
   v_instance_id:=coalesce(v_before_pending->>'attacker_instance_id',v_before_pending->>'attacker_id');
   IF v_event_source_user IS NOT NULL AND v_instance_id IS NOT NULL THEN
     SELECT e.value INTO v_source_card FROM public.room_player_turn_boards b
       CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
       WHERE b.room_id=p_room_id AND b.user_id=v_event_source_user AND e.value->>'instance_id'=v_instance_id LIMIT 1;
     IF v_source_card IS NOT NULL THEN
       PERFORM public.private_card_effect_start_event_v1(p_room_id,v_event_source_user,v_event_source_user,v_source_card,
         'character.acted',jsonb_build_object('turn_number',v_turn,'entry',jsonb_build_object('action_type',p_action)),NULL,false);
     END IF;
   END IF;
 END IF;

 IF p_action='resolve_evidence_attack'
     AND v_before_pending IS NOT NULL
     AND v_before_pending->>'type'='evidence_attack_reveal'
     AND NOT EXISTS(SELECT 1 FROM public.room_match_states WHERE room_id=p_room_id AND pending_action IS NOT NULL)
     AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
    v_event_source_user:=nullif(v_before_pending->>'attacker_user_id','')::uuid;
    v_instance_id:=nullif(v_before_pending->>'attacker_instance_id','');
    IF v_event_source_user IS NOT NULL AND v_instance_id IS NOT NULL THEN
      SELECT e.value INTO v_source_card
        FROM public.room_player_turn_boards b
        CROSS JOIN LATERAL jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) e(value)
        WHERE b.room_id=p_room_id AND b.user_id=v_event_source_user
          AND e.value->>'instance_id'=v_instance_id LIMIT 1;
      IF v_source_card IS NOT NULL THEN
        PERFORM public.private_card_effect_start_event_v1(
          p_room_id,v_event_source_user,v_event_source_user,v_source_card,
          'character.acted',jsonb_build_object('turn_number',v_turn,'entry',jsonb_build_object('action_type',p_action)),NULL,false
        );
      END IF;
    END IF;
  END IF;

  IF p_action='end_turn' THEN
   UPDATE public.room_player_turn_boards b
    SET field_cards=coalesce((SELECT jsonb_agg(
       e.value||jsonb_build_object('ap_bonus',0,'dsl_ap_bonus',0,
         'dsl_keywords',coalesce((SELECT jsonb_agg(k.value) FROM jsonb_array_elements(coalesce(e.value->'dsl_keywords','[]'::jsonb)) k(value)
          WHERE coalesce(nullif(k.value->>'expires_turn_number','')::integer,2147483647)>v_turn),'[]'::jsonb))
       ORDER BY e.ordinality)
      FROM jsonb_array_elements(coalesce(b.field_cards,'[]'::jsonb)) WITH ORDINALITY e(value,ordinality)),'[]'::jsonb),
       partner_mr_card=CASE WHEN b.partner_mr_card IS NULL THEN NULL ELSE b.partner_mr_card||jsonb_build_object('ap_bonus',0,'dsl_ap_bonus',0,
         'dsl_keywords',coalesce((SELECT jsonb_agg(k.value) FROM jsonb_array_elements(coalesce(b.partner_mr_card->'dsl_keywords','[]'::jsonb)) k(value)
          WHERE coalesce(nullif(k.value->>'expires_turn_number','')::integer,2147483647)>v_turn),'[]'::jsonb)) END,
       updated_at=now()
    WHERE b.room_id=p_room_id AND b.user_id=v_user;

   IF NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
     SELECT field_cards,partner_mr_card INTO v_current_field,v_old_card FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_user;
     FOR v_new_card IN SELECT value FROM jsonb_array_elements(coalesce(v_current_field,'[]'::jsonb)) LOOP
       PERFORM public.private_card_effect_start_event_v1(p_room_id,v_user,v_user,v_new_card,
         'player.turn_ended',jsonb_build_object('turn_number',v_turn,'ending_turn_number',v_turn,'source_area','field'),NULL,false);
       IF EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN EXIT; END IF;
     END LOOP;
     IF NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) AND v_old_card IS NOT NULL THEN
       PERFORM public.private_card_effect_start_event_v1(p_room_id,v_user,v_user,v_old_card,
         'player.turn_ended',jsonb_build_object('turn_number',v_turn,'ending_turn_number',v_turn,'source_area','partner'),NULL,false);
     END IF;
   END IF;
 END IF;

 -- Detect field cards that actually entered an owner's remove area during this action.
 IF NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id)
    AND NOT EXISTS(SELECT 1 FROM public.room_match_states WHERE room_id=p_room_id AND pending_action IS NOT NULL) THEN
   FOR v_old_board IN SELECT value FROM jsonb_array_elements(coalesce(v_before_boards,'[]'::jsonb)) LOOP
     v_owner:=nullif(v_old_board->>'user_id','')::uuid;
     FOR v_old_card IN SELECT value FROM jsonb_array_elements(coalesce(v_old_board->'field_cards','[]'::jsonb)) LOOP
       v_instance_id:=v_old_card->>'instance_id';
       IF v_instance_id IS NULL OR v_instance_id='' THEN CONTINUE; END IF;
       SELECT coalesce(field_cards,'[]'::jsonb) INTO v_current_field FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=v_owner;
       SELECT coalesce(remove_cards,'[]'::jsonb) INTO v_current_remove FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=v_owner;
       IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(v_current_field,'[]'::jsonb)) e(value) WHERE e.value->>'instance_id'=v_instance_id)
         AND (
           EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(v_current_remove,'[]'::jsonb)) e(value)
             WHERE e.value->>'instance_id'=v_instance_id AND NOT coalesce((e.value->>'dsl_remove_trigger_queued')::boolean,false))
           OR EXISTS(SELECT 1 FROM public.room_player_turn_boards pb
             WHERE pb.room_id=p_room_id AND pb.user_id=v_owner AND pb.partner_mr_card->>'instance_id'=v_instance_id
               AND NOT coalesce((pb.partner_mr_card->>'dsl_remove_trigger_queued')::boolean,false))
         ) THEN
         PERFORM public.private_card_effect_start_event_v1(p_room_id,v_owner,v_owner,v_old_card,
           'character.removed_from_field',jsonb_build_object('turn_number',v_turn,'removed_on_turn_user_id',v_before_match.current_turn_user_id),NULL,false);
         IF EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN EXIT; END IF;
       END IF;
     END LOOP;
     IF EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN EXIT; END IF;
   END LOOP;
 END IF;

 IF NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id)
    AND NOT EXISTS(SELECT 1 FROM public.room_match_states WHERE room_id=p_room_id AND pending_action IS NOT NULL) THEN
   FOR v_old_board IN SELECT value FROM jsonb_array_elements(coalesce(v_before_evidence,'[]'::jsonb)) LOOP
     v_evidence_owner:=nullif(v_old_board->>'user_id','')::uuid;
     SELECT coalesce(evidence_cards,'[]'::jsonb) INTO v_after_evidence
       FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=v_evidence_owner;
     FOR v_old_evidence_card IN SELECT value FROM jsonb_array_elements(coalesce(v_old_board->'evidence_cards','[]'::jsonb)) LOOP
       IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(v_after_evidence,'[]'::jsonb)) e(value)
         WHERE e.value->>'instance_id'=v_old_evidence_card->>'instance_id')
         AND EXISTS(
           SELECT 1 FROM public.room_player_game_states gs
           CROSS JOIN LATERAL jsonb_array_elements(coalesce(gs.remove_cards,'[]'::jsonb)) removed(value)
           WHERE gs.room_id=p_room_id AND gs.user_id=v_evidence_owner
             AND removed.value->>'instance_id'=v_old_evidence_card->>'instance_id'
         ) THEN
         SELECT user_id INTO v_trigger_owner
           FROM public.room_players
           WHERE room_id=p_room_id AND user_id<>v_evidence_owner
           ORDER BY seat LIMIT 1;
         PERFORM public.private_card_effect_start_event_v1(
           p_room_id,v_evidence_owner,v_evidence_owner,v_old_evidence_card,'evidence.card_removed',
           jsonb_build_object(
             'turn_number',v_turn,
             'evidence_removed_instance_id',v_old_evidence_card->>'instance_id',
             'evidence_owner_user_id',v_evidence_owner::text,
             'removed_evidence_card',v_old_evidence_card,
             'watch_user_id',coalesce(v_trigger_owner,v_evidence_owner)::text,
             'action_character_user_id',coalesce(nullif(v_before_pending->>'attacker_user_id',''),v_trigger_owner::text),
             'action_character_instance_id',coalesce(nullif(v_before_pending->>'attacker_instance_id',''),nullif(v_before_pending->>'attacker_id',''))
           ),NULL,false
         );
         IF EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN EXIT; END IF;
       END IF;
     END LOOP;
     IF EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN EXIT; END IF;
   END LOOP;
 END IF;

 IF p_action='end_turn' AND NOT EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
   PERFORM public.private_card_effect_process_scheduled_returns_v1(p_room_id);
 END IF;
 PERFORM public.private_card_effect_recalculate_continuous_v1(p_room_id);
 RETURN public.get_private_turn_state_v2(p_room_id);
END
$function$
;

UPDATE public.private_card_effect_catalog_v1 SET definitions=$deckdefs$[{"steps":[{"op":"select_cards","max":1,"min":0,"from":"field","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"턴 종료 시까지 AP를 2000 올릴 캐릭터를 최대 1장 선택하세요.","saveAs":"ap_target","optional":true,"targetController":"any"},{"op":"modify_stat","stat":"ap","when":{"fact":"vars.ap_target.count","value":0,"operator":"greater_than"},"amount":2000,"target":"ap_target","duration":"turn_end","stacking":"additive"}],"cardIds":["0011"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0011-on-enter-from-level3-effect","cardNameJa":"円谷光彦","cardNameKo":"츠부라야 미츠히코","conditions":[{"fact":"entry.method","value":["character_ability","event_effect"],"operator":"in"},{"fact":"entry.source.card_type","value":["character","event"],"operator":"in"},{"fact":"entry.source.level","value":3,"operator":"greater_than_or_equal"}]},{"steps":[{"op":"refill_deck_from_remove_area","when":{"fact":"player.deck.count","value":4,"operator":"less_than"},"shuffle":true,"includeRemoveArea":true,"includeRemainingDeck":true},{"op":"peek_top_cards","count":4,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"field":"color","value":"red","operator":"equals"},"prompt":"공개하여 패에 넣을 적 카드를 최대 1장 선택하세요.","saveAs":"selected_red","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected_red","when":{"fact":"vars.selected_red.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected_red","when":{"fact":"vars.selected_red.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariable":"selected_red"},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"vars.selected_red.count","value":0,"operator":"greater_than"},"prompt":"패에 추가한 경우, 리무브할 손패 1장을 선택하세요.","saveAs":"hand_to_remove","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_to_remove","when":{"fact":"vars.selected_red.count","value":0,"operator":"greater_than"}}],"cardIds":["0062"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0062-on-enter","cardNameJa":"ジョディ・スターリング","cardNameKo":"조디 스털링","conditions":[]},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"blue","operator":"equals"}]},"prompt":"공개하여 패에 추가할 청 캐릭터를 최대 1장 선택하세요.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariable":"selected"},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"blue","operator":"equals"},{"field":"level","value":{"fact":"player.deployable_level"},"operator":"less_than_or_equal"}]},"prompt":"현재 등장 가능 레벨(파일 수 + 어시스트 보정) 이하의 청 캐릭터를 최대 1장 등장시킬 수 있습니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"event_effect"}],"cardIds":["0102"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-0102-on-play-diminutive-detective","cardNameJa":"小さくなった名探偵","cardNameKo":"작아진 명탐정","conditions":[],"reviewNotes":{"rationale":"덱 위 3장 중 해당 색상 캐릭터를 최대 1장 공개해 손패에 넣고, 나머지를 원하는 순서로 덱 아래에 둔 뒤 현재 등장 가능 레벨 이하의 같은 색 캐릭터를 최대 1장 등장시킵니다. 현재 등장 가능 레벨은 파일 수에 어시스트 사용 시 1을 더한 값입니다.","sourceText":"자신의 덱の上から3枚を確認し、その中から【blue】キャラを1枚まで公開して手札に加え、残りを好きな順番でデッキの下に移す。手札からFILEエリアの枚数以下のレベルの【blue】キャラを1枚まで登場させる。"}},{"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격"}],"cardIds":["0110"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0110-on-enter-partner-green","cardNameJa":"沖田総司","cardNameKo":"오키타 소지","conditions":[{"fact":"player.partner.color","value":"green","operator":"equals"}]},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"green","operator":"equals"}]},"prompt":"공개하여 패에 추가할 녹 캐릭터를 최대 1장 선택하세요.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariable":"selected"},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"green","operator":"equals"},{"field":"level","value":{"fact":"player.deployable_level"},"operator":"less_than_or_equal"}]},"prompt":"현재 등장 가능 레벨(파일 수 + 어시스트 보정) 이하의 녹 캐릭터를 최대 1장 등장시킬 수 있습니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"event_effect"}],"cardIds":["0116"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-0116-on-play-omamori","cardNameJa":"御守り","cardNameKo":"부적","conditions":[],"reviewNotes":{"rationale":"덱 위 3장 중 해당 색상 캐릭터를 최대 1장 공개해 손패에 넣고, 나머지를 원하는 순서로 덱 아래에 둔 뒤 현재 등장 가능 레벨 이하의 같은 색 캐릭터를 최대 1장 등장시킵니다. 현재 등장 가능 레벨은 파일 수에 어시스트 사용 시 1을 더한 값입니다.","sourceText":"자신의 덱の上から3枚を確認し、その中から【green】キャラを1枚まで公開して手札に加え、残りを好きな順番でデッキの下に移す。手札からFILEエリアの枚数以下のレベルの【green】キャラを1枚まで登場させる。"}},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"white","operator":"equals"}]},"prompt":"공개하여 패에 추가할 백 캐릭터를 최대 1장 선택하세요.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariable":"selected"},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"white","operator":"equals"},{"field":"level","value":{"fact":"player.deployable_level"},"operator":"less_than_or_equal"}]},"prompt":"현재 등장 가능 레벨(파일 수 + 어시스트 보정) 이하의 백 캐릭터를 최대 1장 등장시킬 수 있습니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"event_effect"}],"cardIds":["0130"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-0130-on-play-ladies-gentlemen","cardNameJa":"“Ladies♡ and… Gentlemen!!”","cardNameKo":"“Ladies♡ and… Gentlemen!!”","conditions":[],"reviewNotes":{"rationale":"덱 위 3장 중 해당 색상 캐릭터를 최대 1장 공개해 손패에 넣고, 나머지를 원하는 순서로 덱 아래에 둔 뒤 현재 등장 가능 레벨 이하의 같은 색 캐릭터를 최대 1장 등장시킵니다. 현재 등장 가능 레벨은 파일 수에 어시스트 사용 시 1을 더한 값입니다.","sourceText":"덱 위 3장을 확인하고 백 캐릭터를 최대 1장 공개해 패에 추가한다. 나머지는 원하는 순서로 덱 아래에 둔 뒤 파일 수 이하 레벨의 백 캐릭터를 최대 1장 등장시킨다."}},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"red","operator":"equals"}]},"prompt":"공개하여 패에 추가할 적 캐릭터를 최대 1장 선택하세요.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariable":"selected"},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"red","operator":"equals"},{"field":"level","value":{"fact":"player.deployable_level"},"operator":"less_than_or_equal"}]},"prompt":"현재 등장 가능 레벨(파일 수 + 어시스트 보정) 이하의 적 캐릭터를 최대 1장 등장시킬 수 있습니다.","saveAs":"deployment","optional":true},{"op":"calculate_switch_count","saveAs":"switch_needed","deploymentVariable":"vars.deployment"},{"op":"select_cards","max":0,"min":0,"from":"field","when":{"fact":"vars.switch_needed","value":0,"operator":"greater_than"},"filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"현장에 캐릭터가 5장 있을 경우 교체할 캐릭터를 선택하세요.","saveAs":"switch_targets","maxFrom":"vars.switch_needed","minFrom":"vars.switch_needed","optional":true},{"op":"move_cards","to":"remove_area","from":"switch_targets","when":{"fact":"vars.switch_targets.count","value":0,"operator":"greater_than"}},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"event_effect"}],"cardIds":["0144"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-0144-on-play-mysterious-passenger","cardNameJa":"謎めいた乗客","cardNameKo":"수수께끼의 승객","conditions":[],"reviewNotes":{"rationale":"덱 위 3장 중 해당 색상 캐릭터를 최대 1장 공개해 손패에 넣고, 나머지를 원하는 순서로 덱 아래에 둔 뒤 현재 등장 가능 레벨 이하의 같은 색 캐릭터를 최대 1장 등장시킵니다. 현재 등장 가능 레벨은 파일 수에 어시스트 사용 시 1을 더한 값입니다.","sourceText":"자신의 덱の上から3枚を確認し、その中から【red】キャラを1枚まで公開して手札に加え、残りを好きな順番でデッキの下に移す。手札からFILEエリアの枚数以下のレベルの【red】キャラを1枚まで登場させる。"}},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","modifierId":"partner-yellow-charge"}],"cardIds":["0154"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0154-continuous-partner-yellow-charge","cardNameJa":"風見裕也","cardNameKo":"카자미 유야","conditions":[{"fact":"player.partner.color","value":"yellow","operator":"equals"}],"continuous":true},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"yellow","operator":"equals"}]},"prompt":"공개하여 패에 추가할 황 캐릭터를 최대 1장 선택하세요.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariable":"selected"},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"yellow","operator":"equals"},{"field":"level","value":{"fact":"player.deployable_level"},"operator":"less_than_or_equal"}]},"prompt":"현재 등장 가능 레벨(파일 수 + 어시스트 보정) 이하의 황 캐릭터를 최대 1장 등장시킬 수 있습니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"event_effect"}],"cardIds":["0158"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-0158-on-play-private-eye","cardNameJa":"プライベート・アイ","cardNameKo":"프라이빗 아이","conditions":[],"reviewNotes":{"rationale":"덱 위 3장 중 해당 색상 캐릭터를 최대 1장 공개해 손패에 넣고, 나머지를 원하는 순서로 덱 아래에 둔 뒤 현재 등장 가능 레벨 이하의 같은 색 캐릭터를 최대 1장 등장시킵니다. 현재 등장 가능 레벨은 파일 수에 어시스트 사용 시 1을 더한 값입니다.","sourceText":"덱 위 3장을 확인하고 황 캐릭터를 최대 1장 공개해 패에 추가한다. 나머지는 원하는 순서로 덱 아래에 둔 뒤 파일 수 이하 레벨의 황 캐릭터를 최대 1장 등장시킨다."}},{"notes":"변장으로 등장한 이 캐릭터가 현재 컨택의 주체일 때 1장 드로우하고 해당 컨택에서 AP+1000.","steps":[{"op":"draw_cards","count":1,"destination":"hand"},{"op":"modify_contact_ap","amount":1000}],"cardIds":["0205"],"trigger":{"event":"character.disguised","timing":"after"},"effectId":"card-0205-disguised-draw-and-ap","cardNameJa":"怪盗キッド","cardNameKo":"괴도 키드","conditions":[]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"remove_area","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"white","operator":"equals"},{"field":"level","value":4,"operator":"less_than_or_equal"}]},"prompt":"리무브 에이리어에서 레벨 4 이하 백 캐릭터를 최대 1장 선택해 슬립 상태로 등장시킵니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"rested":true,"entryMethod":"character_ability"}],"cardIds":["0205"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0205-on-enter-lowlevel-white-rested","cardNameJa":"怪盗キッド","cardNameKo":"괴도 키드","conditions":[]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"AP를 턴 종료 시까지 2000 낮출 캐릭터를 최대 1장 선택하세요.","saveAs":"ap_target","optional":true},{"op":"modify_stat","stat":"ap","when":{"fact":"vars.ap_target.count","value":0,"operator":"greater_than"},"amount":-2000,"target":"vars.ap_target","duration":"turn_end","stacking":"add"}],"cardIds":["0211"],"trigger":{"event":"character.disguised","timing":"after"},"effectId":"card-0211-disguised-ap-minus-2000","cardNameJa":"怪盗キッド","cardNameKo":"괴도 키드","conditions":[]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"is_active","operator":"equals","value":true}]},"prompt":"슬립시킬 캐릭터를 최대 1장 선택하세요.","saveAs":"hirameki_target","optional":true},{"op":"rest_cards","when":{"fact":"vars.hirameki_target.count","value":0,"operator":"greater_than"},"target":"vars.hirameki_target"}],"cardIds":["0211"],"trigger":{"event":"evidence.card_removed","timing":"after"},"effectId":"card-0211-hirameki-rest-character","cardNameJa":"怪盗キッド","cardNameKo":"괴도 키드","conditions":[]},{"steps":[{"op":"set_mislead_value","value":1,"target":"source_character","duration":"while_in_field"}],"cardIds":["0223"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0223-mislead-passive","cardNameJa":"ジョディ・スターリング","cardNameKo":"조디 스털링","conditions":[]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"field","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"턴 종료 시까지 AP를 1000 낮출 캐릭터를 최대 1장 선택하세요.","saveAs":"ap_target","optional":true,"targetController":"any"},{"op":"modify_stat","stat":"ap","when":{"fact":"vars.ap_target.count","value":0,"operator":"greater_than"},"amount":-1000,"target":"ap_target","duration":"turn_end","stacking":"additive"}],"cardIds":["0223"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0223-on-enter-ap-minus-1000","cardNameJa":"ジョディ・スターリング","cardNameKo":"조디 스털링","conditions":[]},{"steps":[{"op":"remove_top_evidence_silently"},{"op":"move_source_to_faceup_evidence"}],"cardIds":["0249"],"trigger":{"event":"player.turn_ended","scope":"field_watch","timing":"after"},"effectId":"card-0249-end-turn-swap-evidence","cardNameJa":"犯人","cardNameKo":"범인","oncePerTurn":true},{"steps":[{"op":"move_source_to_remove_area"}],"cardIds":["0249"],"trigger":{"event":"character.entered_field","scope":"field_watch","timing":"after"},"effectId":"card-0249-remove-other-culprit-entry","cardNameJa":"犯人","cardNameKo":"범인","conditions":[{"fact":"entry.source.card_name","value":"犯人","operator":"name_matches"},{"fact":"source.instance_id","value":{"fact":"entry.source.instance_id"},"operator":"not_equals"},{"fact":"entry.controller_is_source_controller","value":true,"operator":"equals"}]},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"cardIds":["0264"],"trigger":{"event":"character.acted","timing":"after"},"effectId":"card-0264-action-draw-at-three","cardNameJa":"結成 少年探偵団","cardNameKo":"결성 소년탐정단","conditions":[{"fact":"source.under_cards.count","value":3,"operator":"greater_than_or_equal"}]},{"steps":[{"op":"gain_evidence","count":1}],"cardIds":["0264"],"trigger":{"event":"character.acted","timing":"after"},"effectId":"card-0264-action-evidence-at-five","cardNameJa":"結成 少年探偵団","cardNameKo":"결성 소년탐정단","conditions":[{"fact":"source.under_cards.count","value":5,"operator":"greater_than_or_equal"}]},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","duration":"while_condition_true","modifierId":"detective-boys-charge"}],"cardIds":["0264"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0264-continuous-charge-from-attachments","cardNameJa":"結成 少年探偵団","cardNameKo":"결성 소년탐정단","conditions":[{"fact":"source.under_cards.count","value":1,"operator":"greater_than_or_equal"}],"continuous":true},{"steps":[{"op":"select_cards","max":5,"min":0,"from":"remove_area","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"少年探偵団","operator":"has_trait"}]},"prompt":"이 카드 아래에 겹칠, 카드명이 서로 다른 소년탐정단 캐릭터를 최대 5장 선택하세요.","saveAs":"attachments","optional":true,"uniqueBy":"card_name"},{"op":"attach_cards","to":"source_character","from":"attachments"}],"cardIds":["0264"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0264-on-enter-attach-detective-boys","cardNameJa":"結成 少年探偵団","cardNameKo":"결성 소년탐정단","conditions":[]},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge_case","duration":"while_condition_true","modifierId":"fbi-0320-partner-red-charge-case","displayNameKo":"돌격 [사건]"}],"cardIds":["0320"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0320-continuous-red-partner-charge-case","cardNameJa":"赤井秀一","cardNameKo":"아카이 슈이치","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"}],"continuous":true,"reviewNotes":{"sourceText":"【パートナー赤】〚突撃［事件］〛"}},{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"상대에게 증거 1장을 주고 레벨 7 이하 캐릭터 1장을 리무브할까요?","saveAs":"give","choices":["yes","no"],"reactionId":"fbi-0320-give-evidence-for-remove"},{"op":"gain_evidence","when":{"fact":"vars.give","value":"yes","operator":"equals"},"count":1,"targetOwner":"opponent"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","when":{"fact":"vars.give","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"}]},"prompt":"리무브할 레벨 7 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"allOf":[{"fact":"vars.give","value":"yes","operator":"equals"},{"fact":"vars.target.count","value":0,"operator":"greater_than"}]}}],"cardIds":["0320"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0320-on-enter-give-evidence-remove-level7","cardNameJa":"赤井秀一","cardNameKo":"아카이 슈이치","conditions":[],"reviewNotes":{"sourceText":"相手に証拠を1つ与えてもよい。そうした場合、レベル7以下のキャラを1枚まで選び、リムーブする。"}},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"greater_than_or_equal"},{"anyOf":[{"field":"card_name","value":"赤井秀一","operator":"name_matches"},{"field":"card_name","value":"ライ","operator":"name_matches"}]}]},"prompt":"비용으로 리무브할 자신의 레벨 7 이상 아카이 슈이치 또는 라이 1장을 선택하세요.","saveAs":"cost","optional":false},{"op":"move_cards","to":"remove_area","from":"cost"},{"op":"ready_source_character"}],"cardIds":["0321"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0321-activated-ready-by-removing-akai-or-rye","cardNameJa":"沖矢昴","cardNameKo":"오키야 스바루","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"oncePerTurn":true,"reviewNotes":{"sourceText":"【パートナー赤】【宣言】【ターン1】〚現場にいるレベル7以上のカード名［赤井秀一］かレベル7以上のカード名［ライ］をリムーブする〛：このキャラをアクティブにする。"},"activationLabelKo":"아카이 슈이치 또는 라이를 리무브하고 액티브"},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","duration":"while_condition_true","modifierId":"fbi-0321-continuous-charge","displayNameKo":"돌격"}],"cardIds":["0321"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0321-continuous-charge","cardNameJa":"沖矢昴","cardNameKo":"오키야 스바루","conditions":[],"continuous":true,"reviewNotes":{"sourceText":"〚突撃〛"}},{"steps":[{"op":"set_continuous_stat","stat":"ap","amount":1000,"target":"source_character","duration":"while_condition_true","modifierId":"fbi-0321-red-partner-own-turn-ap"}],"cardIds":["0321"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0321-continuous-red-partner-ap-plus-1000","cardNameJa":"沖矢昴","cardNameKo":"오키야 스바루","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"continuous":true,"reviewNotes":{"sourceText":"【パートナー赤】【自分ターン中】AP＋1000"}},{"steps":[{"op":"set_continuous_stat","stat":"lp","amount":1,"target":"source_character","duration":"while_condition_true"}],"cardIds":["0375"],"effectId":"card-0375-continuous-incident-lp-plus-one","cardNameJa":"犯人","cardNameKo":"범인","conditions":[{"fact":"player.case_phase","value":"incident","operator":"equals"}],"continuous":true,"trigger":{"event":"continuous.recalculate","timing":"continuous"}},{"steps":[{"op":"set_continuous_stat","stat":"ap","amount":2000,"target":"source_character","duration":"while_condition_true"}],"cardIds":["0375"],"effectId":"card-0375-continuous-solution-ap-plus-2000","cardNameJa":"犯人","cardNameKo":"범인","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"}],"continuous":true,"trigger":{"event":"continuous.recalculate","timing":"continuous"}},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"black","operator":"equals"}]},"prompt":"공개하여 패에 추가할 흑 캐릭터를 최대 1장 선택하세요.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariable":"selected"},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"black","operator":"equals"},{"field":"level","value":{"fact":"player.deployable_level"},"operator":"less_than_or_equal"}]},"prompt":"현재 등장 가능 레벨(파일 수 + 어시스트 보정) 이하의 흑 캐릭터를 최대 1장 등장시킬 수 있습니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"event_effect"}],"cardIds":["0381"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-0381-on-play-shadow-of-karasuma","cardNameJa":"烏丸蓮耶の影","cardNameKo":"카라스마 렌야의 그림자","conditions":[],"reviewNotes":{"rationale":"덱 위 3장 중 해당 색상 캐릭터를 최대 1장 공개해 손패에 넣고, 나머지를 원하는 순서로 덱 아래에 둔 뒤 현재 등장 가능 레벨 이하의 같은 색 캐릭터를 최대 1장 등장시킵니다. 현재 등장 가능 레벨은 파일 수에 어시스트 사용 시 1을 더한 값입니다.","sourceText":"자신의 덱の上から3枚を確認し、その中から【black】キャラを1枚まで公開して手札に加え、残りを好きな順番でデッキの下に移す。手札からFILEエリアの枚数以下のレベルの【black】キャラを1枚まで登場させる。"}},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"haya","duration":"while_condition_true"}],"cardIds":["0390"],"effectId":"card-0390-partner-black-swift","cardNameJa":"バーボン","cardNameKo":"버본","conditions":[{"fact":"player.partner.color","value":"black","operator":"equals"}],"continuous":true,"trigger":{"event":"continuous.recalculate","timing":"continuous"}},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","duration":"while_condition_true"}],"cardIds":["0393"],"effectId":"card-0393-partner-black-charge","cardNameJa":"ウォッカ","cardNameKo":"워커","conditions":[{"fact":"player.partner.color","value":"black","operator":"equals"}],"continuous":true,"trigger":{"event":"continuous.recalculate","timing":"continuous"}},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":1,"from":"hand","filter":{"field":"card_name","value":"毛利蘭","operator":"name_matches"},"prompt":"비용으로 공개할 모리 란 1장을 손패에서 선택하세요.","saveAs":"mouri_ran","optional":false},{"op":"reveal_cards","to":["opponent"],"from":"mouri_ran","triggerHandReveal":true,"awaitAcknowledgement":true},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"ap_current","value":8000,"operator":"less_than_or_equal"}]},"prompt":"덱 아래로 이동시킬 AP 8000 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"deck_bottom","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["0408"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0408-activated-reveal-mouri-ran-return-character","cardNameJa":"工藤新一","cardNameKo":"쿠도 신이치","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"oncePerTurn":true,"activationLabelKo":"턴당 1회 · 모리 란 공개 비용으로 AP 8000 이하 캐릭터 덱 아래 이동"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"}]},"prompt":"턴 종료 시까지 컨택 중인 모든 캐릭터를 리무브하는 효과를 부여할 FBI 캐릭터를 최대 1장 선택하세요.","saveAs":"watch","optional":true},{"op":"grant_contact_remove","when":{"fact":"vars.watch.count","value":0,"operator":"greater_than"},"target":"vars.watch"}],"cardIds":["0438"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0438-activated-grant-contact-remove","cardNameJa":"赤井秀一","cardNameKo":"아카이 슈이치","conditions":[],"oncePerTurn":true,"reviewNotes":{"sourceText":"【宣言】【ターン1】自分の現場にいる〚特徴［FBI］〛のキャラを1枚まで選び、ターン終了時まで「このキャラがレベル7以下のキャラとコンタクトしたとき、コンタクト中のすべてのキャラをリムーブする。」を与える。"},"activationLabelKo":"FBI 캐릭터에 컨택 리무브 효과 부여"},{"steps":[{"op":"set_continuous_stat","stat":"level","amount":-1,"target":"opponent_field_characters","duration":"while_condition_true","modifierId":"fbi-0438-own-turn-opponent-level-minus-one"}],"cardIds":["0438"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0438-continuous-opponent-level-minus-one","cardNameJa":"赤井秀一","cardNameKo":"아카이 슈이치","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"continuous":true,"reviewNotes":{"sourceText":"【自分ターン中】相手の現場にいるキャラをレベル－1する。"}},{"steps":[{"op":"remove_all_contacting_characters"}],"cardIds":["0438"],"trigger":{"event":"character.contact_started","scope":"field_watch","timing":"before"},"effectId":"card-0438-field-watch-remove-contacting-pair","cardNameJa":"赤井秀一","cardNameKo":"아카이 슈이치","conditions":[{"fact":"contact.watch_target_involved","value":true,"operator":"equals"},{"fact":"contact.other.level","value":7,"operator":"less_than_or_equal"}],"reviewNotes":{"sourceText":"このキャラがレベル7以下のキャラとコンタクトしたとき、コンタクト中のすべてのキャラをリムーブする。"}},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"},{"field":"level","value":6,"operator":"less_than_or_equal"}]},"prompt":"패에서 레벨 6 이하 FBI 캐릭터를 최대 1장 선택해 등장시킬 수 있습니다.","saveAs":"deployment","optional":true},{"op":"calculate_switch_count","saveAs":"switch_needed","deploymentVariable":"vars.deployment"},{"op":"select_cards","max":0,"min":0,"from":"field","when":{"fact":"vars.switch_needed","value":0,"operator":"greater_than"},"filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"현장에 캐릭터가 5장 있을 경우 교체할 캐릭터를 선택하세요.","saveAs":"switch_targets","maxFrom":"vars.switch_needed","minFrom":"vars.switch_needed","optional":true},{"op":"move_cards","to":"remove_area","from":"switch_targets","when":{"fact":"vars.switch_targets.count","value":0,"operator":"greater_than"}},{"op":"calculate_switch_count","saveAs":"switch_needed","deploymentVariable":"vars.deployment"},{"op":"select_cards","max":0,"min":0,"from":"field","when":{"fact":"vars.switch_needed","value":0,"operator":"greater_than"},"filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"현장에 캐릭터가 5장 있을 경우 교체할 캐릭터를 선택하세요.","saveAs":"switch_targets","maxFrom":"vars.switch_needed","minFrom":"vars.switch_needed","optional":true},{"op":"move_cards","to":"remove_area","from":"switch_targets","when":{"fact":"vars.switch_targets.count","value":0,"operator":"greater_than"}},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"character_ability"}],"cardIds":["0438"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0438-on-enter-draw-and-deploy-fbi","cardNameJa":"赤井秀一","cardNameKo":"아카이 슈이치","conditions":[],"reviewNotes":{"sourceText":"【登場時】カードを1枚引く。手札からレベル6以下の〚特徴［FBI］〛のキャラを1枚まで登場させる。Q&Aにより現場5枚時はスイッチ可能。"}},{"steps":[{"op":"set_continuous_stat","stat":"lp","amount":1,"target":"source_character","duration":"while_condition_true","modifierId":"fbi-0448-solution-lp-plus-one"}],"cardIds":["0448"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0448-continuous-solution-lp-plus-one","cardNameJa":"アンドレ・キャメル","cardNameKo":"안드레 캐멀","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"}],"continuous":true,"reviewNotes":{"sourceText":"【解決編】LP＋1"}},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"}]},"prompt":"사건편 등장 효과로 리무브할 손패의 FBI 캐릭터를 최대 1장 선택하세요.","saveAs":"cost","optional":true},{"op":"move_cards","to":"remove_area","from":"cost","when":{"fact":"vars.cost.count","value":0,"operator":"greater_than"}},{"op":"draw_cards","when":{"fact":"vars.cost.count","value":0,"operator":"greater_than"},"count":2,"destination":"hand"}],"cardIds":["0448"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0448-on-enter-incident-discard-fbi-draw-two","cardNameJa":"アンドレ・キャメル","cardNameKo":"안드레 캐멀","conditions":[{"fact":"player.case_phase","value":"incident","operator":"equals"}],"reviewNotes":{"sourceText":"【事件編】【登場時】手札から〚特徴［FBI］〛のキャラを1枚リムーブしてもよい。そうした場合、カードを2枚引く。"}},{"steps":[{"op":"set_continuous_stat","stat":"ap","amount":2000,"target":"source_character","duration":"while_condition_true","modifierId":"bond-yamato-ap"}],"cardIds":["0501"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0501-continuous-bond-yamato-ap","cardNameJa":"諸伏高明","cardNameKo":"모로후시 타카아키","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"player.field.has_card_name","value":"大和敢助","operator":"equals"}],"continuous":true},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","duration":"while_condition_true","modifierId":"nagano-police-charge"}],"cardIds":["0501"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0501-continuous-nagano-police-charge","cardNameJa":"諸伏高明","cardNameKo":"모로후시 타카아키","conditions":[{"fact":"player.remove_area.count_matching_trait","trait":"長野県警","value":2,"cardType":"character","operator":"greater_than_or_equal"}],"continuous":true},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"hand","prompt":"비용으로 리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost"},{"op":"set_turn_flag","key":"mouri_detective_cut_in_lock"}],"cardIds":["0513"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0513-activated-discard-to-lock-mouri-agency-cutin","cardNameJa":"妃英理","cardNameKo":"키사키 에리","conditions":[{"fact":"player.field.has_card_name","value":"毛利小五郎","operator":"name_matches"}],"oncePerTurn":true,"activationLabelKo":"턴당 1회 · 손패 1장 리무브, 모리 탐정 사무소 캐릭터 행동 컷인 봉쇄"},{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"키사키 에리를 슬립시켜 손패의 레벨 6 이하 쿠도 신이치 또는 모리 탐정 사무소 캐릭터를 등장시키고 1장 드로우할까요?","saveAs":"deploy_choice","choices":["yes","no"],"reactionId":"b05007p-on-enter-sleep-deploy"},{"op":"pay_cost","cost":"sleep_source_character","when":{"fact":"vars.deploy_choice","value":"yes","operator":"equals"}},{"op":"select_cards","max":1,"min":0,"from":"hand","when":{"fact":"vars.deploy_choice","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":6,"operator":"less_than_or_equal"},{"anyOf":[{"field":"card_name","value":"工藤新一","operator":"name_matches"},{"field":"trait","value":"毛利探偵事務所","operator":"has_trait"}]}]},"prompt":"손패에서 레벨 6 이하 쿠도 신이치 또는 모리 탐정 사무소 캐릭터를 최대 1장 선택하세요.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"allOf":[{"fact":"vars.deploy_choice","value":"yes","operator":"equals"},{"fact":"vars.deployment.count","value":0,"operator":"greater_than"}]},"entryMethod":"character_ability"},{"op":"draw_cards","when":{"fact":"vars.deploy_choice","value":"yes","operator":"equals"},"count":1,"destination":"hand"}],"cardIds":["0513"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0513-on-enter-sleep-deploy-and-draw","cardNameJa":"妃英理","cardNameKo":"키사키 에리","conditions":[]},{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"비용으로 손패 1장 또는 현장 캐릭터에 세트된 카드 1장 중 무엇을 리무브할까요?","saveAs":"cost_type","choices":["hand","attachment"],"reactionId":"b05052-cost-zone"},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"vars.cost_type","value":"hand","operator":"equals"},"prompt":"리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.hand_cost.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":1,"min":1,"from":"attached_cards","when":{"fact":"vars.cost_type","value":"attachment","operator":"equals"},"prompt":"리무브할 세트 카드를 선택하세요.","saveAs":"attachment_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"attachment_cost","when":{"fact":"vars.attachment_cost.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":1,"min":0,"from":"remove_area","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":3,"operator":"less_than_or_equal"}]},"prompt":"리무브 에이리어에서 레벨 3 이하 캐릭터를 최대 1장 선택해 등장시킵니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"character_ability"}],"cardIds":["0554"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0554-activated-bond-shinichi-recovers-level3","cardNameJa":"工藤優作","cardNameKo":"쿠도 유사쿠","conditions":[{"fact":"player.field.has_card_name","value":"工藤新一","operator":"equals"}],"oncePerTurn":true,"activationLabelKo":"인연: 쿠도 신이치 · 비용을 지불하고 레벨 3 이하 캐릭터 등장"},{"steps":[{"op":"set_continuous_stat","stat":"ap","amount":3000,"target":"source_character","duration":"while_condition_true","modifierId":"bond-yukiko-ap-3000"},{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","duration":"while_condition_true","modifierId":"bond-yukiko-charge"}],"cardIds":["0554"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0554-bond-yukiko-continuous-ap-charge","cardNameJa":"工藤優作","cardNameKo":"쿠도 유사쿠","conditions":[{"fact":"player.field.has_card_name","value":"工藤有希子","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"continuous":true},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":8,"operator":"less_than_or_equal"}]},"prompt":"리무브할 레벨 8 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["0569"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0569-activated-sleep-remove-level8","cardNameJa":"ジェイムズ・ブラック","cardNameKo":"제임스 블랙","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"},{"fact":"player.field.count_matching_trait.FBI","value":3,"operator":"greater_than_or_equal"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"source.is_active","value":true,"operator":"equals"}],"reviewNotes":{"sourceText":"【パートナー赤】【宣言】【スリープ】：レベル8以下のキャラを1枚まで選び、リムーブする。この能力は自分の現場に〚特徴［FBI］〛のキャラが3枚以上いる場合に宣言できる。"},"activationLabelKo":"슬립하고 레벨 8 이하 캐릭터 리무브"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"is_active","operator":"equals","value":true}]},"prompt":"슬립시킬 캐릭터를 최대 1장 선택하세요.","saveAs":"hirameki_target","optional":true},{"op":"rest_cards","when":{"fact":"vars.hirameki_target.count","value":0,"operator":"greater_than"},"target":"vars.hirameki_target"}],"cardIds":["0569"],"trigger":{"event":"evidence.card_removed","timing":"after"},"effectId":"card-0569-hirameki-rest-character","cardNameJa":"ジェイムズ・ブラック","cardNameKo":"제임스 블랙","conditions":[],"reviewNotes":{"sourceText":"【ヒラメキ】キャラを1枚まで選び、スリープさせる。"}},{"steps":[{"op":"filter_cards","from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"},{"field":"color","value":"black","operator":"equals"}]},"saveAs":"available_deployments"},{"op":"offer_reaction","when":{"fact":"vars.available_deployments.count","value":0,"operator":"greater_than"},"prompt":"FILE 6장 이상 조건을 충족했습니다. 버본을 리무브하고 손패의 레벨 7 이하 흑색 캐릭터를 최대 1장 등장시킬까요?","saveAs":"remove_self","choices":["yes","no"]},{"op":"move_source_to_remove_area","when":{"fact":"vars.remove_self","value":"yes","operator":"equals"}},{"op":"select_cards","max":1,"min":0,"from":"hand","when":{"fact":"vars.remove_self","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"},{"field":"color","value":"black","operator":"equals"}]},"prompt":"손패에서 레벨 7 이하의 흑색 캐릭터를 최대 1장 선택하세요.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"}}],"cardIds":["0604"],"trigger":{"event":"character.acted","timing":"after"},"effectId":"card-0604-file-six-action-remove-self-deploy-black","cardNameJa":"バーボン","cardNameKo":"버본","conditions":[{"fact":"player.file.count","value":6,"operator":"greater_than_or_equal"}],"oncePerTurn":true},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","duration":"while_condition_true"}],"cardIds":["0604"],"effectId":"card-0604-partner-black-charge","cardNameJa":"バーボン","cardNameKo":"버본","conditions":[{"fact":"player.partner.color","value":"black","operator":"equals"}],"continuous":true,"trigger":{"event":"continuous.recalculate","timing":"continuous"}},{"steps":[{"op":"offer_reaction","prompt":"덱 위 3장을 리무브할까요? 리무브한 카드 중 경찰 캐릭터가 있으면 턴 종료 시까지 돌격을 얻습니다.","saveAs":"remove_top_three","choices":["yes","no"]},{"op":"peek_top_cards","when":{"fact":"vars.remove_top_three","value":"yes","operator":"equals"},"count":3,"saveAs":"seen","allowFewer":true},{"op":"filter_cards","from":"seen","when":{"fact":"vars.remove_top_three","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"경찰","operator":"has_trait"}]},"saveAs":"police_cards"},{"op":"move_cards","to":"remove_area","from":"seen","when":{"fact":"vars.remove_top_three","value":"yes","operator":"equals"}},{"op":"grant_keyword","when":{"fact":"vars.police_cards.count","value":0,"operator":"greater_than"},"target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격"}],"cardIds":["0619"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0619-on-enter-remove-top-three-police-charge","cardNameJa":"諸伏景光","cardNameKo":"모로후시 히로미츠","conditions":[{"fact":"player.partner.color","value":"yellow","operator":"equals"}],"reviewNotes":{"rationale":"파트너가 황색일 때 등장하면서 덱 위 최대 3장을 실제 리무브 에이리어로 옮긴다. 그 카드 중 특징 [경찰]인 캐릭터가 한 장 이상 있으면 이 캐릭터에게 턴 종료까지 돌격을 부여한다.","sourceText":"【パートナー黄】【登場時】デッキの上から3枚をリムーブしてもよい。このことにより〚特徴［警察］〛を持つキャラがリムーブされた場合、このキャラはターン終了時まで〚突撃〛を得る。"}},{"steps":[{"op":"peek_top_cards","count":1,"saveAs":"top","allowFewer":true},{"op":"move_cards","to":"remove_area","from":"top","when":{"fact":"vars.top.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":2,"min":0,"from":"remove_area","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"}],"anyOf":[{"field":"trait","value":"探偵","operator":"has_trait"},{"field":"trait","value":"少年探偵団","operator":"has_trait"}]},"prompt":"리무브 에이리어에서 특징 [탐정] 또는 [소년탐정단] 캐릭터를 최대 2장 선택해 이 카드 아래에 겹칩니다.","saveAs":"attached","optional":true},{"op":"attach_cards","from":"attached"}],"cardIds":["0631"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0631-on-enter-remove-top-and-attach-detective","cardNameJa":"江戸川コナン","cardNameKo":"에도가와 코난","conditions":[]},{"steps":[{"op":"set_continuous_stat","stat":"ap","amount":1000,"target":"source_character","duration":"while_condition_true","modifierId":"conan-0631-ap-per-under-card","amountPerUnderCard":true}],"cardIds":["0631"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0631-own-turn-ap-per-under-card","cardNameJa":"江戸川コナン","cardNameKo":"에도가와 코난","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"continuous":true},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","displayNameKo":"돌격"}],"cardIds":["0631"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0631-solution-charge","cardNameJa":"江戸川コナン","cardNameKo":"에도가와 코난","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"}],"continuous":true},{"steps":[{"op":"reveal_until_match","from":"deck","match":{"allOf":[{"field":"level","value":7,"operator":"greater_than_or_equal"},{"field":"card_name","value":"工藤新一","operator":"name_matches"}]},"saveAs":"search_result","oneByOne":true,"whenNoMatch":"shuffle_all_back","publicReveal":true,"includeMatchingCard":true,"awaitActorAcknowledgement":true},{"op":"move_cards","to":"hand","from":"search_result.matched","when":{"fact":"vars.search_result.matched_count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_zone","to":"deck_bottom","from":"search_result.revealed","order":"preserve","selectedVariable":"search_result.matched"},{"op":"shuffle_deck"}],"cardIds":["0636"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0636-on-enter-search-shinichi","cardNameJa":"毛利蘭","cardNameKo":"모리 란","conditions":[{"fact":"player.partner.color","value":"blue","operator":"equals"}]},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"cardIds":["0691"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0691-enter-solution-bond-yusaku-draw","cardNameJa":"工藤有希子","cardNameKo":"쿠도 유키코","conditions":[{"fact":"player.field.has_card_name","value":"工藤優作","operator":"equals"},{"fact":"player.case_phase","value":"solution","operator":"equals"}]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"is_active","operator":"equals","value":true}]},"prompt":"슬립시킬 캐릭터를 최대 1장 선택하세요.","saveAs":"hirameki_target","optional":true},{"op":"rest_cards","when":{"fact":"vars.hirameki_target.count","value":0,"operator":"greater_than"},"target":"vars.hirameki_target"}],"cardIds":["0691"],"trigger":{"event":"evidence.card_removed","timing":"after"},"effectId":"card-0691-hirameki-rest-character","cardNameJa":"工藤有希子","cardNameKo":"쿠도 유키코","conditions":[]},{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"FILE 6장 이상입니다. 조디 스털링을 리무브하고 레벨 6 이하 FBI 캐릭터를 최대 1장 등장시킬까요?","saveAs":"replace","choices":["yes","no"],"reactionId":"fbi-0697-file-six-replace-self"},{"op":"move_source_to_remove_area","when":{"fact":"vars.replace","value":"yes","operator":"equals"}},{"op":"select_cards","max":1,"min":0,"from":"hand","when":{"fact":"vars.replace","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"},{"field":"level","value":6,"operator":"less_than_or_equal"}]},"prompt":"등장시킬 레벨 6 이하 FBI 캐릭터를 최대 1장 선택하세요.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"allOf":[{"fact":"vars.replace","value":"yes","operator":"equals"},{"fact":"vars.deployment.count","value":0,"operator":"greater_than"}]},"entryMethod":"character_ability"}],"cardIds":["0697"],"trigger":{"event":"character.acted","timing":"after"},"effectId":"card-0697-action-end-remove-self-deploy-fbi","cardNameJa":"ジョディ・スターリング","cardNameKo":"조디 스털링","conditions":[{"fact":"player.file.count","value":6,"operator":"greater_than_or_equal"}],"reviewNotes":{"sourceText":"【FILE6】このキャラのアクション終了時、このキャラを現場からリムーブしてもよい。そうした場合、手札からレベル6以下の〚特徴［FBI］〛のキャラを1枚まで登場させる。"}},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"},{"op":"investigate_opponent_deck","count":1,"prompt":"상대가 덱 위 1장을 공개하고 덱 아래로 옮깁니다.","saveAs":"investigated"},{"op":"select_cards","max":1,"min":0,"from":"hand","when":{"fact":"vars.investigated.has_level_at_most_7","value":true,"operator":"equals"},"prompt":"조사로 레벨 7 이하 카드가 발견되었습니다. 리무브할 손패를 최대 1장 선택하세요.","saveAs":"hand_to_remove","optional":true},{"op":"move_cards","to":"remove_area","from":"hand_to_remove","when":{"fact":"vars.hand_to_remove.count","value":0,"operator":"greater_than"}}],"cardIds":["0703"],"trigger":{"event":"character.activated_ability","timing":"immediate"},"effectId":"card-0703-activated-investigate-one","cardNameJa":"安室透＆榎本梓","cardNameKo":"아무로 토오루 & 에노모토 아즈사","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"oncePerTurn":true,"activationTiming":"turn","allowPartnerArea":true,"activationLabelKo":"턴 1 · 1장 드로우 후 조사 1"},{"steps":[{"op":"reveal_opponent_hand","prompt":"상대가 손패를 공개합니다. 공개 확인 후 원래 손패로 되돌립니다."},{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":9,"operator":"less_than_or_equal"}]},"prompt":"리무브할 상대 레벨 9 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"targetOwner":"opponent"}],"cardIds":["0703"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0703-on-enter-partner-yellow-reveal-and-remove","cardNameJa":"安室透＆榎本梓","cardNameKo":"아무로 토오루 & 에노모토 아즈사","conditions":[{"fact":"player.partner.color","value":"yellow","operator":"equals"}],"ruleTextNoteKo":"사용자 확정 해석: 등장 시 상대 플레이어의 손패 전체를 공개하고 상대의 확인을 기다린 뒤, 상대 현장에 있는 레벨 9 이하 캐릭터를 최대 1장 선택해 상대 리무브 에이리어로 이동한다. 손패는 공개 확인 후 원래 상태로 되돌린다."},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","from":"opponent_evidence","min":0,"max":1,"optional":true,"saveAs":"evidence_to_bottom","prompt":"덱 맨 아래로 옮길 상대 증거를 최대 1장 선택하세요. 앞면·뒷면 및 증거의 위치와 관계없이 선택할 수 있습니다."},{"op":"move_cards","from":"evidence_to_bottom","to":"deck_bottom"},{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"less_than_or_equal","value":8000}]},"prompt":"상대가 앞면 증거로 얻을 AP 8000 이하 현장 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"target","to":"evidence_area","faceUp":true,"when":{"fact":"vars.target.count","operator":"greater_than","value":0}},{"op":"gain_evidence","count":1,"faceUp":true,"targetOwner":"opponent","when":{"fact":"vars.target.has_rarity_mr","operator":"equals","value":true}}],"cardIds":["0704"],"trigger":{"event":"character.activated_ability","timing":"immediate"},"effectId":"card-0704-activated-opponent-evidence-and-character","cardNameJa":"松田陣平","cardNameKo":"마츠다 진페이","conditions":[{"fact":"player.partner.color","value":"yellow","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"source.is_active","value":true,"operator":"equals"}],"oncePerTurn":true,"activationTiming":"turn","activationLabelKo":"선언 · 슬립: 상대 증거 1장 덱 맨 아래 이동 · AP 8000 이하 캐릭터를 앞면 증거로 확보","reviewNotes":{"sourceText":"【파트너 황】【선언】【턴 1】【슬립】 - 상대의 증거를 1개까지 선택하여 덱의 맨 아래로 옮긴다. 상대방 현장에 있는 AP 8000 이하의 캐릭터를 1장까지 선택하면, 상대방은 그 카드를 앞면이 보이도록 한 채 증거로 얻는다. 상대방 현장에 있는 MR 캐릭터를 선택한 경우, 상대방은 덱의 카드 중 맨 위 1장을 앞면이 보이도록 한 채 증거로 얻는다.","rationale":"자신의 파트너 색상이 황인 자신의 턴에, 이 캐릭터가 액티브 상태일 때 턴당 1회 선언한다. 비용으로 이 캐릭터를 슬립시킨 뒤 상대 증거 중 앞면/뒷면이나 배열 위치에 관계없이 1장까지 골라 상대 덱 맨 아래로 옮긴다. 이어 상대 현장의 현재 AP 8000 이하 캐릭터를 1장까지 선택해 앞면 증거로 이동한다. 선택한 캐릭터가 MR 또는 MRP이면 공통 카드 이동 함수가 해당 카드를 상대 MR 파트너 에이리어로 보낸다. 이 경우 선택한 카드 대신 상대 덱 맨 위 카드 1장을 앞면 증거로 얻는다. MR/MRP 판별은 선택 변수 배열 안의 실제 카드 rarity 메타데이터를 검사한다."}},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"is_active","operator":"equals","value":true}]},"prompt":"슬립 상태로 만들 캐릭터를 최대 1장 선택하세요.","saveAs":"rest_target","optional":true},{"op":"rest_cards","target":"rest_target"}],"cardIds":["0704"],"trigger":{"event":"evidence.card_removed","scope":"field_watch","timing":"after"},"effectId":"card-0704-hirameki-rest-character","cardNameJa":"松田陣平","cardNameKo":"마츠다 진페이","conditions":[]},{"notes":"자신의 FILE 6장 이상, 해당 캐릭터와의 컨택으로 상대 캐릭터가 실제 리무브되었을 때만 선택지 제공.","steps":[{"op":"offer_reaction","actor":"controller","prompt":"파일이 6장 이상이고 상대 캐릭터를 컨택으로 리무브했습니다. 하기와라 치하야를 리무브하고 손패의 경찰 캐릭터를 등장시킬까요?","saveAs":"remove_self","choices":["yes","no"],"reactionId":"b06087p-contact-removed-opponent"},{"op":"move_cards","to":"remove_area","from":"source_character","when":{"fact":"vars.remove_self","value":"yes","operator":"equals"}},{"op":"select_cards","max":1,"min":0,"from":"hand","when":{"fact":"vars.remove_self","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"},{"field":"trait","value":"警察","operator":"has_trait"},{"field":"card_id","value":"0706","operator":"not_equals"}]},"prompt":"손패에서 하기와라 치하야 이외의 레벨 7 이하 경찰 캐릭터를 최대 1장 선택해 등장시킵니다.","saveAs":"police_deployment","optional":true},{"op":"move_cards","to":"field","from":"police_deployment","when":{"fact":"vars.police_deployment.count","value":0,"operator":"greater_than"},"entryMethod":"character_ability"}],"cardIds":["0706"],"trigger":{"event":"character.contact_removed_opponent","timing":"after"},"effectId":"card-0706-contact-remove-opponent-police-deploy","cardNameJa":"萩原千速","cardNameKo":"하기와라 치하야","conditions":[{"fact":"player.file.count","value":6,"operator":"greater_than_or_equal"},{"fact":"player.hand.count_matching_trait","trait":"警察","value":1,"cardType":"character","levelMax":7,"operator":"greater_than_or_equal","excludeCardId":"0706"}]},{"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격"}],"cardIds":["0706"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0706-on-enter-partner-yellow-charge","cardNameJa":"萩原千速","cardNameKo":"하기와라 치하야","conditions":[{"fact":"player.partner.color","value":"yellow","operator":"equals"}],"reviewNotes":{"rationale":"파트너 색상이 황일 때 등장한 턴부터 액션할 수 있도록 턴 종료까지 돌격을 부여한다.","sourceText":"【パートナー黄】 - 〚突撃〛"}},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"警視庁","operator":"has_trait"}]},"prompt":"공개하여 패에 추가할 경시청 캐릭터를 최대 1장 선택하세요.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariable":"selected"}],"cardIds":["0707"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0707-on-enter-search-keishicho","cardNameJa":"宮本由美","cardNameKo":"미야모토 유미","conditions":[]},{"steps":[{"op":"remove_all_field_characters"},{"op":"move_top_file_cards","to":"hand","count":2},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"},{"field":"color","value":"black","operator":"equals"}]},"prompt":"손패에서 레벨 7 이하의 흑색 캐릭터를 최대 1장 선택해 등장시킵니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"}},{"op":"set_next_hint_disabled"}],"cardIds":["0721"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-0721-solution-remove-all-and-deploy-black","cardNameJa":"カッ","cardNameKo":"캇","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"player.partner.color","value":"black","operator":"equals"}],"activationLabelKo":"모든 캐릭터 리무브 후 파일 회수·전개"},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"remove_area","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":4,"operator":"less_than_or_equal"},{"field":"trait","value":"警視庁","operator":"has_trait"}]},"prompt":"리무브 에이리어에서 레벨 4 이하 경시청 캐릭터를 최대 1장 선택해 등장시킵니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"character_ability"},{"op":"grant_keyword","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"target":"vars.deployment","keyword":"charge_case","duration":"turn_end","displayNameKo":"돌격[사건]"},{"op":"schedule_move_to_deck_bottom","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"target":"vars.deployment"}],"cardIds":["0732"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0732-activated-deploy-tokyo-police-temporary-charge-return","cardNameJa":"目暮十三","cardNameKo":"메구레 쥬조","conditions":[],"activationTiming":"turn","activationLabelKo":"선언 · 경시청 캐릭터 등장 후 턴 종료 시 덱 아래로 이동"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":8,"operator":"less_than_or_equal"}]},"prompt":"상대 현장에서 레벨 8 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"field_target","optional":true},{"op":"select_cards","max":1,"min":0,"from":"opponent_remove_area","when":{"fact":"vars.field_target.count","value":0,"operator":"greater_than"},"filter":{"field":"card_name","value":{"fact":"vars.field_target.0.card.name"},"operator":"name_matches"},"prompt":"상대 리무브 에이리어에서 선택한 캐릭터와 카드명이 같은 카드를 최대 1장 선택하세요.","saveAs":"remove_target","optional":true},{"op":"move_unselected_to_deck_bottom","from":"vars.field_target","order":"player_choice","chooser":"opponent","orderPrompt":"상대가 선택한 두 카드를 원하는 순서로 덱 아래에 놓습니다.","selectedOnly":true,"selectedVariables":["field_target","remove_target"]}],"cardIds":["0735"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0735-on-enter-opponent-field-and-same-name-remove-return","cardNameJa":"工藤新一","cardNameKo":"쿠도 신이치","conditions":[{"fact":"player.partner.color","value":"blue","operator":"equals"}]},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"field","filter":{"allOf":[{"field":"controller","value":"self","operator":"equals"},{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":6,"operator":"greater_than_or_equal"},{"field":"color","value":"red","operator":"equals"},{"field":"is_active","value":true,"operator":"equals"}]},"prompt":"비용으로 슬립시킬 레벨 6 이상 적 캐릭터 1장을 선택하세요. 효과 발동 캐릭터 자신도 선택할 수 있습니다.","saveAs":"cost_target","optional":false},{"op":"pay_cost","cost":"sleep_selected_character","targetVariable":"cost_target"},{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"}]},"prompt":"리무브할 상대 레벨 7 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"targetOwner":"opponent"}],"cardIds":["0796"],"trigger":{"event":"character.activated_ability","timing":"immediate"},"effectId":"card-0796-activated-remove-level7","cardNameJa":"沖矢昴","cardNameKo":"오키야 스바루","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"player.hand.count","value":2,"operator":"less_than_or_equal"},{"fact":"source.status","value":["rested","stunned"],"operator":"in"}],"oncePerTurn":true,"activationLabelKo":"레벨 7 이하 캐릭터 리무브","allowStunnedSource":true,"allowRestedSource":true,"requiresRestedOrStunnedSource":true},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":8,"operator":"less_than_or_equal"}]},"prompt":"리무브할 상대 레벨 8 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"targetOwner":"opponent"}],"cardIds":["0796"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0796-on-enter-partner-red-hand-check","cardNameJa":"沖矢昴","cardNameKo":"오키야 스바루","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"},{"fact":"opponent.hand.count","value":{"fact":"player.hand.count"},"operator":"greater_than_or_equal"}],"ruleTextNote":"일본어 원문은 상대 손패 수가 자신의 손패 수 이상(>=)이라고 되어 있어 원문을 우선했습니다."},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"evidence_area","filter":{"field":"face_up","value":false,"operator":"equals"},"prompt":"앞면으로 뒤집을 자신의 뒷면 증거 1장을 선택하세요.","saveAs":"evidence_to_flip","optional":false},{"op":"flip_evidence","from":"vars.evidence_to_flip","count":1},{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"턴 종료 시까지 레벨을 1 낮출 상대 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"modify_stat","stat":"level","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"amount":-1,"target":"vars.target","duration":"turn_end","stacking":"additive"}],"cardIds":["0806"],"trigger":{"event":"case.activated_ability","timing":"after"},"effectId":"card-0806-case-solution-activated-flip-evidence-level-down","cardNameJa":"揺れる心","cardNameKo":"흔들리는 마음","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"player.field.count_matching_trait.FBI","value":1,"operator":"greater_than_or_equal"}],"oncePerTurn":true,"reviewNotes":{"sourceText":"【解決編】【宣言】【ターン1】〚裏向きの証拠を1つ表向きにする〛：相手の現場にいるキャラを1枚まで選び、ターン終了時までレベル－1する。この能力は自分の現場に〚特徴［FBI］〛のキャラがいる場合に宣言できる。"},"activationLabelKo":"뒷면 증거를 뒤집고 상대 레벨 하락"},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"player.hand.count","value":1,"operator":"greater_than_or_equal"},"prompt":"사건이 해결편이 되었으므로 리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.hand_cost.count","value":0,"operator":"greater_than"}}],"cardIds":["0806"],"trigger":{"event":"case.solution_entered","timing":"after"},"effectId":"card-0806-solution-enter-discard-hand","cardNameJa":"揺れる心","cardNameKo":"흔들리는 마음","conditions":[],"reviewNotes":{"sourceText":"この事件が解決編になったとき、自分は手札を1枚リムーブする。"}},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":1,"from":"both_fields","filter":{"allOf":[{"field":"controller","value":"self","operator":"equals"},{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"},{"field":"trait","value":"警視庁","operator":"has_trait"}]},"prompt":"덱 아래로 보낼 자신의 레벨 7 이하 경시청 캐릭터 1장을 선택하세요.","saveAs":"police_to_bottom","optional":false},{"op":"move_cards","to":"deck_bottom","from":"police_to_bottom"},{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"리무브할 상대 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"targetOwner":"opponent"}],"cardIds":["0808"],"trigger":{"event":"character.activated_ability","timing":"immediate"},"effectId":"card-0808-activated-partner-yellow-file5-police-bottom-remove","cardNameJa":"風見裕也","cardNameKo":"카자미 유야","conditions":[{"fact":"player.partner.color","value":"yellow","operator":"equals"},{"fact":"player.file.count","value":5,"operator":"greater_than_or_equal"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"source.is_active","value":true,"operator":"equals"}],"activationTiming":"turn","activationLabelKo":"파트너 황 · FILE 5 · 경시청 캐릭터 덱 아래 이동 후 리무브"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"}]},"prompt":"리무브할 상대 레벨 7 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"targetOwner":"opponent"}],"cardIds":["0808"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0808-on-enter-remove-level7","cardNameJa":"風見裕也","cardNameKo":"카자미 유야","conditions":[]},{"steps":[{"op":"select_cards","max":100,"min":0,"from":"hand","filter":{"allOf":[{"field":"color","value":"black","operator":"equals"},{"field":"keyword","value":"カットイン","operator":"has_keyword"}]},"prompt":"손패에서 리무브할 흑색 컷인 카드를 원하는 만큼 선택하세요.","saveAs":"discarded","optional":true},{"op":"move_cards","to":"remove_area","from":"discarded","when":{"fact":"vars.discarded.count","value":0,"operator":"greater_than"}},{"op":"draw_cards","countFrom":"vars.discarded","destination":"hand"}],"cardIds":["0829"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0829-entry-discard-black-cutins-draw-equal","cardNameJa":"犯人","cardNameKo":"범인"},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"}]},"prompt":"비용으로 리무브할 손패의 FBI 캐릭터 1장을 선택하세요.","saveAs":"cost","optional":false},{"op":"move_cards","to":"remove_area","from":"cost"},{"op":"draw_cards","count":1,"destination":"hand"},{"op":"draw_cards","when":{"fact":"vars.cost.has_level_at_least_8","value":true,"operator":"equals"},"count":1,"destination":"hand"}],"cardIds":["0884"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0884-activated-discard-fbi-draw","cardNameJa":"赤井秀一＆ジョディ・スターリング","cardNameKo":"아카이 슈이치&조디 스털링","conditions":[],"oncePerTurn":true,"reviewNotes":{"sourceText":"【宣言】【ターン1】〚手札から特徴［FBI］のキャラを1枚リムーブする〛：カードを1枚引く。このコストによってレベル8以上のキャラをリムーブした場合、カードを1枚引く。この能力はパートナーエリアでも宣言できる。"},"allowPartnerArea":true,"activationLabelKo":"FBI 캐릭터를 리무브하고 드로우"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":9,"operator":"less_than_or_equal"}]},"prompt":"리무브할 레벨 9 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["0884"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0884-activated-partner-red-remove-level9","cardNameJa":"赤井秀一＆ジョディ・スターリング","cardNameKo":"아카이 슈이치&조디 스털링","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"},{"fact":"player.field.count_matching_trait.FBI","value":2,"operator":"greater_than_or_equal"}],"oncePerTurn":true,"reviewNotes":{"sourceText":"【パートナー赤】【宣言】【ターン1】レベル9以下のキャラを1枚まで選び、リムーブする。この能力は自分の現場に〚特徴［FBI］〛のキャラが2枚以上いる場合に宣言できる。"},"activationLabelKo":"레벨 9 이하 캐릭터 리무브"},{"steps":[{"op":"modify_contact_target_level","amount":-1},{"op":"modify_contact_ap","when":{"fact":"contact.target.level","value":6,"operator":"less_than_or_equal"},"amount":3000}],"cardIds":["0886"],"trigger":{"event":"character.contact_started","timing":"before"},"effectId":"card-0886-contact-target-level-down-and-ap-up","cardNameJa":"アンドレ・キャメル","cardNameKo":"안드레 캐멀","conditions":[],"reviewNotes":{"sourceText":"このキャラがアクション［キャラ］したとき、指定したキャラをターン終了時までレベル－1する。そのキャラがレベル6以下の場合、アクション終了時までこのキャラをAP＋3000する。"}},{"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격"}],"cardIds":["0886"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0886-on-enter-grant-charge-if-other-fbi","cardNameJa":"アンドレ・キャメル","cardNameKo":"안드레 캐멀","conditions":[{"fact":"player.field.count_matching_trait.FBI","value":2,"operator":"greater_than_or_equal"}],"reviewNotes":{"sourceText":"【登場時】自分の現場にこのキャラ以外の〚特徴［FBI］〛のキャラがいる場合、ターン終了時までこのキャラは〚突撃〛を持つ。"}},{"steps":[{"op":"remove_contact_target"}],"cardIds":["0935"],"trigger":{"event":"character.contact_started","timing":"before"},"effectId":"card-0935-contact-remove-opponent-before-cutin","cardNameJa":"犯人","cardNameKo":"범인","conditions":[{"fact":"player.partner.color","value":"black","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}]},{"steps":[{"op":"offer_reaction","prompt":"히라메키를 발동해 덱 위에서 최대 5장을 리무브할까요?","saveAs":"activate_hirameki","choices":["yes","no"]},{"op":"remove_top_deck_cards_and_refresh_excluding_source_if_empty","when":{"fact":"vars.activate_hirameki","value":"yes","operator":"equals"},"count":5}],"cardIds":["0935"],"trigger":{"event":"evidence.card_removed","timing":"after"},"effectId":"card-0935-hirameki-remove-top-five-and-refresh","cardNameJa":"犯人","cardNameKo":"범인"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"hand","prompt":"손패 1장을 리무브하면 이 컨택 동안 마츠다 진페이 AP를 +3000 합니다.","saveAs":"hand_cost","optional":true},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.hand_cost.count","value":0,"operator":"greater_than"}},{"op":"modify_contact_ap","when":{"fact":"vars.hand_cost.count","value":0,"operator":"greater_than"},"amount":3000}],"cardIds":["0938"],"trigger":{"event":"character.contact_started","timing":"after"},"effectId":"card-0938-contact-start-discard-for-ap-3000","cardNameJa":"松田陣平","cardNameKo":"마츠다 진페이","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"contact.source.ap","value":{"fact":"contact.target.ap"},"operator":"less_than"},{"fact":"player.hand.count","value":0,"operator":"greater_than"}],"oncePerTurn":true,"reviewNotes":{"sourceText":"【자신의 턴 중】【턴 1】 - 이 캐릭터가, 이 캐릭터보다 AP가 높은 캐릭터와 컨택했을 때, 패 1장을 리무브해도 된다. 그렇게 했을 경우, 해당 컨택 동안 이 캐릭터의 AP를 +3000한다.","rationale":"oncePerTurn=true로 턴당 1회만 발동한다. 컨택 대상의 AP가 이 캐릭터보다 높을 때 손패 1장 리무브를 선택하면 해당 컨택 동안 AP+3000을 적용하며, 상대 현장의 레벨 7 이상 액티브 캐릭터만 지정할 수 있는 제한은 D11007/ID0938 전용 액션 검증 로직에서 적용한다."}},{"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격"}],"cardIds":["0938"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0938-on-enter-partner-yellow-charge","cardNameJa":"松田陣平","cardNameKo":"마츠다 진페이","conditions":[{"fact":"player.partner.color","value":"yellow","operator":"equals"}],"reviewNotes":{"rationale":"파트너 황 조건부 돌격은 이 DSL 정의로 처리한다. 상대 현장의 레벨 7 이상 액티브 캐릭터만 액션 대상으로 지정하는 제한은 D11007/ID0938 전용 타깃 검증 로직에서 처리하며, 턴 1회 컨택 시작 시 AP가 더 높은 상대와 컨택할 때 손패 1장 리무브 후 AP+3000 효과는 별도 정의 card-0938-contact-start-discard-for-ap-3000의 oncePerTurn로 실행한다.","sourceText":"【파트너 황】 - 〚돌격〛（등장한 턴부터 바로 액션 수행 가능）"}},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","displayNameKo":"돌격"}],"cardIds":["0949"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0949-continuous-charge","cardNameJa":"毛利蘭","cardNameKo":"모리 란","conditions":[],"continuous":true},{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"쿠도 신이치 또는 모리 란이 능력 비용으로 공개되었습니다. 손패 1장을 리무브하고 레벨 7 이하 캐릭터를 리무브할까요?","saveAs":"trigger_choice","choices":["yes","no"]},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"vars.trigger_choice","value":"yes","operator":"equals"},"prompt":"리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.trigger_choice","value":"yes","operator":"equals"}},{"op":"select_cards","max":1,"min":0,"from":"both_fields","when":{"allOf":[{"fact":"vars.trigger_choice","value":"yes","operator":"equals"},{"fact":"vars.hand_cost.count","value":0,"operator":"greater_than"}]},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"}]},"prompt":"리무브할 레벨 7 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["0949"],"trigger":{"event":"hand.card_revealed_for_cost","scope":"field_watch","timing":"after"},"effectId":"card-0949-reveal-kudo-or-mouri-discard-and-remove-level7","cardNameJa":"毛利蘭","cardNameKo":"모리 란","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"player.hand.count","value":0,"operator":"greater_than"},{"fact":"event.revealed_kudo_or_ran","value":true,"operator":"equals"},{"fact":"player.field.has_card_name","operator":"name_matches","value":"工藤新一"}],"oncePerTurn":true,"activationLabelKo":"턴당 1회 · 쿠도 신이치/모리 란 공개 비용 후 손패 리무브 및 레벨 7 이하 리무브"},{"steps":[{"op":"set_continuous_stat","stat":"ap","amount":1000,"target":"source_character","duration":"while_condition_true","modifierId":"bond-toichi-ap-1000"}],"cardIds":["0980"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0980-bond-toichi-continuous-ap","cardNameJa":"工藤優作","cardNameKo":"쿠도 유사쿠","conditions":[{"fact":"player.field.has_card_name","value":"黒羽盗一","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"continuous":true},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge_character","duration":"while_condition_true","modifierId":"always-charge-character"}],"cardIds":["0980"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0980-continuous-charge-character","cardNameJa":"工藤優作","cardNameKo":"쿠도 유사쿠","conditions":[],"continuous":true},{"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge_case","duration":"turn_end","displayNameKo":"돌격[사건]"}],"cardIds":["0980"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0980-enter-bond-yukiko-charge-case","cardNameJa":"工藤優作","cardNameKo":"쿠도 유사쿠","conditions":[{"fact":"player.field.has_card_name","value":"工藤有希子","operator":"equals"}]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"remove_area","filter":{"field":"card_name","value":"工藤優作","operator":"name_matches"},"prompt":"리무브 에이리어에서 쿠도 유사쿠를 최대 1장 선택해 손패로 가져옵니다.","saveAs":"recovered","optional":true},{"op":"move_cards","to":"hand","from":"recovered","when":{"fact":"vars.recovered.count","value":0,"operator":"greater_than"}}],"cardIds":["0981"],"trigger":{"event":"character.disguised","timing":"after"},"effectId":"card-0981-disguised-recover-yusaku","cardNameJa":"黒羽盗一","cardNameKo":"쿠로바 도이치","conditions":[]},{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"이 카드를 슬립시켜 레벨 6 이하 쿠도 유사쿠를 등장시킬까요? 등장시키면 덱 위 카드를 뒷면으로 세트하고 1장 드로우합니다.","saveAs":"deploy_choice","choices":["yes","no"],"reactionId":"b09038p-enter-deploy"},{"op":"pay_cost","cost":"sleep_source_character","when":{"fact":"vars.deploy_choice","value":"yes","operator":"equals"}},{"op":"select_cards","max":1,"min":0,"from":"hand","when":{"fact":"vars.deploy_choice","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"card_name","value":"工藤優作","operator":"name_matches"},{"field":"level","value":6,"operator":"less_than_or_equal"}]},"prompt":"손패에서 레벨 6 이하 쿠도 유사쿠를 최대 1장 선택해 등장시킵니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"character_ability"},{"op":"attach_top_card","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"target":"vars.deployment"},{"op":"draw_cards","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"count":1,"destination":"hand"}],"cardIds":["0981"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0981-enter-sleep-deploy-yusaku-stack-draw","cardNameJa":"黒羽盗一","cardNameKo":"쿠로바 도이치","conditions":[]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"remove_area","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"}]},"prompt":"리무브 에이리어에서 패에 추가할 FBI 캐릭터를 최대 1장 선택하세요.","saveAs":"recovered","optional":true},{"op":"move_cards","to":"hand","from":"recovered","when":{"fact":"vars.recovered.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"vars.recovered.count","value":0,"operator":"greater_than"},"prompt":"패에 추가한 경우, 리무브할 손패 1장을 선택하세요.","saveAs":"discard","optional":false},{"op":"move_cards","to":"remove_area","from":"discard","when":{"fact":"vars.recovered.count","value":0,"operator":"greater_than"}}],"cardIds":["1003"],"trigger":{"event":"evidence.card_removed","timing":"after"},"effectId":"card-1003-hirameki-recover-fbi-discard","cardNameJa":"ジェイムズ・ブラック","cardNameKo":"제임스 블랙","conditions":[],"reviewNotes":{"sourceText":"【ヒラメキ】自分のリムーブエリアにある〚特徴［FBI］〛のキャラを1枚まで選び、手札に加える。加えた場合、手札を1枚リムーブする。"}},{"steps":[{"op":"filter_cards","from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"}]},"saveAs":"fbi_in_hand"},{"op":"offer_reaction","when":{"fact":"vars.fbi_in_hand.count","value":3,"operator":"greater_than_or_equal"},"actor":"controller","prompt":"손패에서 FBI 캐릭터 3장을 공개하고 카드 1장을 뽑을까요?","saveAs":"reveal","choices":["yes","no"],"reactionId":"fbi-1003-reveal-three-fbi-draw"},{"op":"select_cards","max":3,"min":3,"from":"hand","when":{"fact":"vars.reveal","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"}]},"prompt":"공개할 손패의 FBI 캐릭터 3장을 선택하세요.","saveAs":"revealed","optional":false},{"op":"reveal_cards","to":["opponent"],"from":"revealed","when":{"fact":"vars.reveal","value":"yes","operator":"equals"},"awaitAcknowledgement":true},{"op":"draw_cards","when":{"fact":"vars.reveal","value":"yes","operator":"equals"},"count":1,"destination":"hand"}],"cardIds":["1003"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1003-on-enter-reveal-three-fbi-draw","cardNameJa":"ジェイムズ・ブラック","cardNameKo":"제임스 블랙","conditions":[{"fact":"player.hand.count","value":3,"operator":"greater_than_or_equal"}],"reviewNotes":{"sourceText":"【登場時】手札から〚特徴［FBI］〛のキャラを3枚公開してもよい。そうした場合、カードを1枚引く。"}},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"hand","prompt":"비용으로 리무브할 손패 1장을 선택하세요.","saveAs":"cost","optional":false},{"op":"move_cards","to":"remove_area","from":"cost"},{"op":"grant_keyword","when":{"fact":"vars.cost.count","value":0,"operator":"greater_than"},"target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격"}],"cardIds":["1004"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1004-activated-discard-hand-grant-charge","cardNameJa":"ジョディ・スターリング","cardNameKo":"조디 스털링","conditions":[{"fact":"player.hand.count","value":1,"operator":"greater_than_or_equal"}],"reviewNotes":{"sourceText":"【宣言】〚手札を1枚リムーブする〛：ターン終了時までこのキャラは〚突撃〛を持つ。"},"activationLabelKo":"손패 1장을 리무브하고 돌격 부여"},{"steps":[{"op":"peek_top_cards","count":1,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"}]},"prompt":"덱 위에서 공개한 FBI 캐릭터를 최대 1장 패에 추가할 수 있습니다.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariable":"selected"}],"cardIds":["1004"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1004-on-enter-peek-fbi-character","cardNameJa":"ジョディ・スターリング","cardNameKo":"조디 스털링","conditions":[],"reviewNotes":{"sourceText":"【登場時】自分のデッキのカードを上から1枚見る。その中から〚特徴［FBI］〛のキャラを1枚まで公開して手札に加え、残りを好きな順番でデッキの下に移す。"}},{"steps":[{"op":"ready_cards_that_used_keyword","turn":"ending_turn","keyword":"haya","includePartnerArea":true}],"cardIds":["1010"],"trigger":{"event":"player.turn_ended","timing":"after"},"effectId":"card-1010-end-turn-ready-haya-users","cardNameJa":"萩原千速&萩原研二","cardNameKo":"하기와라 치하야&하기와라 켄지"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"remove_area","filter":{"anyOf":[{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":6,"operator":"less_than_or_equal"},{"field":"trait","value":"神奈川県警","operator":"has_trait"}]},{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":6,"operator":"less_than_or_equal"},{"field":"keyword","value":"haya","operator":"has_keyword"}]}]},"prompt":"패에 추가할 레벨 6 이하 가나가와현 경찰 또는 질풍 보유 캐릭터를 최대 1장 선택하세요.","saveAs":"recovered","optional":true},{"op":"move_cards","to":"hand","from":"recovered","when":{"fact":"vars.recovered.count","value":0,"operator":"greater_than"}},{"op":"mark_keyword_activated","keyword":"haya"}],"cardIds":["1010"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1010-first-entry-haya-recover","cardNameJa":"萩原千速&萩原研二","cardNameKo":"하기와라 치하야&하기와라 켄지","conditions":[{"fact":"entry.is_first_character_this_turn","value":true,"operator":"equals"}]},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":9,"operator":"less_than_or_equal"}]},"prompt":"리무브할 상대 레벨 9 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"targetOwner":"opponent"}],"cardIds":["1010"],"trigger":{"event":"character.activated_ability","timing":"immediate"},"effectId":"card-1010-partner-yellow-activated-remove","cardNameJa":"萩原千速&萩原研二","cardNameKo":"하기와라 치하야&하기와라 켄지","conditions":[{"fact":"player.partner.color","value":"yellow","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"source.is_active","value":true,"operator":"equals"}],"activationLabelKo":"파트너 황 · 슬립 리무브"},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"ap_current","value":8000,"operator":"less_than_or_equal"}]},"prompt":"리무브할 상대 캐릭터(AP 8000 이하)를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"targetOwner":"opponent"}],"cardIds":["1013"],"trigger":{"event":"character.activated_ability","timing":"immediate"},"effectId":"card-1013-activated-remove-low-ap","cardNameJa":"萩原研二","cardNameKo":"하기와라 켄지","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"source.is_active","value":true,"operator":"equals"},{"fact":"player.field.has_keyword.haya","value":true,"operator":"equals"}],"activationLabelKo":"질풍 조건부 슬립·리무브"},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"reveal_cards","to":["all"],"from":"seen","awaitAcknowledgement":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"keyword","value":"haya","operator":"has_keyword"}]},"prompt":"공개해 패에 넣을 질풍/돌격 보유 캐릭터를 최대 1장 선택하세요.","saveAs":"chosen","optional":true},{"op":"move_cards","to":"hand","from":"chosen","when":{"fact":"vars.chosen.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_zone","to":"remove_area","from":"seen","order":"preserve","selectedVariable":"chosen"},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"vars.chosen.has_level_at_least_8","value":true,"operator":"equals"},"prompt":"레벨 8 이상 카드를 패에 추가했다면, 리무브할 손패 1장을 선택하세요.","saveAs":"hand_to_remove","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_to_remove","when":{"fact":"vars.chosen.has_level_at_least_8","value":true,"operator":"equals"}}],"cardIds":["1013"],"trigger":{"event":"character.removed_from_field","timing":"after"},"effectId":"card-1013-opponent-turn-field-remove","cardNameJa":"萩原研二","cardNameKo":"하기와라 켄지","conditions":[{"fact":"turn.is_opponent_turn","value":true,"operator":"equals"}],"afterResolve":{"note":"선택한 카드가 없으면 손패 이동과 추가 리무브는 건너뜁니다.","removeHandOnlyIfSelectedCardLevelAtLeast":8},"activationLabelKo":"상대 턴 현장 리무브 효과"},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"field","filter":{"allOf":[{"field":"controller","value":"self","operator":"equals"},{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"警察","operator":"has_trait"}]},"prompt":"턴 종료 시까지 AP를 2000 올릴 자신의 경찰 캐릭터를 최대 1장 선택하세요.","saveAs":"ap_target","optional":true},{"op":"modify_stat","stat":"ap","when":{"fact":"vars.ap_target.count","value":0,"operator":"greater_than"},"amount":2000,"target":"ap_target","duration":"turn_end","stacking":"additive"}],"cardIds":["1015"],"trigger":{"event":"character.activated_ability","timing":"immediate"},"effectId":"card-1015-activated-police-ap-plus-2000","cardNameJa":"宮本由美","cardNameKo":"미야모토 유미","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"source.is_active","value":true,"operator":"equals"}],"activationTiming":"turn","activationLabelKo":"슬립 · 경찰 캐릭터 AP +2000"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"remove_area","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":6,"operator":"less_than_or_equal"},{"field":"trait","value":"警察","operator":"has_trait"}]},"prompt":"패에서 등장시킬 레벨 6 이하 경찰 캐릭터를 최대 1장 선택하세요.","saveAs":"recovered","optional":true},{"op":"move_cards","to":"field","from":"recovered","when":{"fact":"vars.recovered.count","value":0,"operator":"greater_than"},"entryMethod":"character_ability"}],"cardIds":["1015"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1015-solution-first-entry-recover-police","cardNameJa":"宮本由美","cardNameKo":"미야모토 유미","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"entry.is_first_character_this_turn","value":true,"operator":"equals"}]},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"ap_current","value":8000,"operator":"less_than_or_equal"}]},"prompt":"AP 8000 이하 캐릭터를 최대 1장 선택해 리무브합니다.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1039"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1039-declare-remove-character-ap-8000","cardNameJa":"犯人","cardNameKo":"범인","conditions":[],"oncePerTurn":true,"activationLabelKo":"AP 8000 이하 캐릭터 리무브"},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"}]},"prompt":"레벨 7 이하 캐릭터를 최대 1장 선택해 리무브합니다.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1040"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1040-declare-remove-character-level-7","cardNameJa":"犯人","cardNameKo":"범인","conditions":[{"fact":"player.event.has_culprit_trait","value":true,"operator":"equals"}],"oncePerTurn":true,"activationLabelKo":"레벨 7 이하 캐릭터 리무브"},{"steps":[{"op":"offer_reaction","prompt":"파트너 슬립, 손패 1장과 FILE 위 2장을 리무브하고, 서로 다른 레벨의 범인 캐릭터를 최대 5장 등장시킬까요?","saveAs":"perform","choices":["yes","no"]},{"op":"pay_cost","cost":"sleep_partner","when":{"fact":"vars.perform","value":"yes","operator":"equals"}},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"vars.perform","value":"yes","operator":"equals"},"prompt":"코스트로 리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost"},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.perform","value":"yes","operator":"equals"}},{"op":"move_top_file_cards","to":"remove_area","when":{"fact":"vars.perform","value":"yes","operator":"equals"},"count":2},{"op":"select_cards","max":5,"min":0,"from":"remove_area","when":{"fact":"vars.perform","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":8,"operator":"less_than_or_equal"},{"field":"trait","value":"犯人","operator":"has_trait"}]},"prompt":"리무브 영역에서 레벨 8 이하의 특징 [범인] 캐릭터를 서로 다른 레벨로 최대 5장 선택하세요.","saveAs":"deployment","optional":true,"uniqueBy":"level"},{"op":"calculate_switch_count","when":{"fact":"vars.perform","value":"yes","operator":"equals"},"saveAs":"switch_needed","deploymentVariable":"vars.deployment"},{"op":"select_cards","max":0,"min":0,"from":"field","when":{"allOf":[{"fact":"vars.perform","value":"yes","operator":"equals"},{"fact":"vars.switch_needed","value":0,"operator":"greater_than"}]},"filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"현장 캐릭터가 5장을 초과하는 경우, 교체할 기존 캐릭터를 선택하세요.","saveAs":"switch_targets","maxFrom":"vars.switch_needed","minFrom":"vars.switch_needed","optional":true},{"op":"move_cards","to":"remove_area","from":"switch_targets","when":{"allOf":[{"fact":"vars.perform","value":"yes","operator":"equals"},{"fact":"vars.switch_targets.count","value":0,"operator":"greater_than"}]}},{"op":"move_cards","to":"field","from":"deployment","when":{"allOf":[{"fact":"vars.perform","value":"yes","operator":"equals"},{"fact":"vars.deployment.count","value":0,"operator":"greater_than"}]}},{"op":"set_next_hint_disabled","when":{"fact":"vars.perform","value":"yes","operator":"equals"}}],"cardIds":["1044"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-1044-event-deploy-different-level-culprits","cardNameJa":"キッ","cardNameKo":"킷","conditions":[{"fact":"player.event.has_culprit_trait","value":true,"operator":"equals"},{"fact":"player.partner.color","value":"black","operator":"equals"},{"fact":"player.partner.is_active","value":true,"operator":"equals"},{"fact":"player.hand.count","value":1,"operator":"greater_than_or_equal"},{"fact":"player.file.count_non_partner","value":2,"operator":"greater_than_or_equal"}],"activationLabelKo":"범인 캐릭터 최대 5장 전개"},{"steps":[{"op":"remove_all_deck_and_refresh"},{"op":"reveal_all_evidence"},{"op":"win_game"}],"cardIds":["1046"],"trigger":{"event":"case.activated_ability","timing":"after"},"effectId":"card-1046-culprits-crime-case-effect","cardNameJa":"犯人たちの犯行","cardNameKo":"범인들의 범행","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"player.evidence.count_matching_trait.culprit","value":8,"operator":"greater_than_or_equal"},{"fact":"player.deck.count","value":0,"operator":"greater_than"}],"oncePerTurn":true,"activationLabelKo":"범인들의 범행"},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":9,"operator":"less_than_or_equal"}]},"prompt":"리무브할 레벨 9 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1057"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1057-activated-remove-level9","cardNameJa":"工藤新一","cardNameKo":"쿠도 신이치","conditions":[],"activationLabelKo":"레벨 9 이하 캐릭터 리무브"},{"steps":[{"op":"set_continuous_stat","stat":"ap","amount":1000,"target":"own_field_characters_except_source","duration":"while_condition_true","modifierId":"non-blue-case-other-field-ap-1000"}],"cardIds":["1057"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-1057-continuous-nonblue-case-other-field-ap-1000","cardNameJa":"工藤新一","cardNameKo":"쿠도 신이치","conditions":[{"fact":"player.event.has_non_blue_color","value":true,"operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"continuous":true},{"steps":[{"op":"modify_stat","stat":"ap","amount":1000,"target":"source_character","duration":"turn_end","stacking":"add"}],"cardIds":["1071"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1071-on-enter-character-ability-ap-plus-1000","cardNameJa":"工藤新一","cardNameKo":"쿠도 신이치","conditions":[{"fact":"entry.method","value":["character_ability"],"operator":"in"}]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"field":"card_name","value":"毛利蘭","operator":"name_matches"},"prompt":"패에서 모리 란을 최대 1장 공개해 쿠도 신이치에게 돌격을 부여할 수 있습니다.","saveAs":"mouri_ran","optional":true},{"op":"reveal_cards","to":["opponent"],"from":"mouri_ran","when":{"fact":"vars.mouri_ran.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"grant_keyword","when":{"fact":"vars.mouri_ran.count","value":0,"operator":"greater_than"},"target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격"}],"cardIds":["1071"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1071-on-enter-reveal-mouri-ran-for-charge","cardNameJa":"工藤新一","cardNameKo":"쿠도 신이치","conditions":[{"fact":"player.partner.color","value":"blue","operator":"equals"}]},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"move_source_to_remove_area"},{"op":"select_cards","max":1,"min":1,"from":"hand","prompt":"코스트로 리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"리무브할 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1109"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1109-activated-remove-source-discard-and-remove-character","cardNameJa":"ジョディ・スターリング","cardNameKo":"조디 스털링","conditions":[{"fact":"player.field.has_level5_no_original_ability","value":true,"operator":"equals"},{"fact":"player.hand.count","value":1,"operator":"greater_than_or_equal"}],"reviewNotes":{"sourceText":"【宣言】【スリープ】〚このキャラをリムーブエリアに移し、手札を1枚リムーブする〛：キャラを1枚まで選び、リムーブする。この能力は自分の現場に【カットイン】と【ヒラメキ】以外の元の能力を持たないレベル5以上のキャラがいる場合に宣言できる。"},"activationLabelKo":"조디 스털링과 손패를 리무브하고 캐릭터 리무브"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"}]},"prompt":"리무브할 레벨 7 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}},{"op":"draw_cards","count":1,"destination":"hand"}],"cardIds":["1109"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1109-on-enter-remove-level7-draw","cardNameJa":"ジョディ・スターリング","cardNameKo":"조디 스털링","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"}],"reviewNotes":{"sourceText":"【パートナー赤】【登場時】レベル7以下のキャラを1枚まで選び、リムーブする。カードを1枚引く。"}},{"steps":[{"op":"peek_top_cards","count":2,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"anyOf":[{"field":"card_name","operator":"name_matches","value":"降谷零"},{"field":"card_name","operator":"name_matches","value":"諸伏景光"},{"field":"card_name","operator":"name_matches","value":"伊達航"},{"field":"card_name","operator":"name_matches","value":"萩原研二"},{"field":"card_name","operator":"name_matches","value":"松田陣平"}]}]},"prompt":"공개하여 패에 추가할 경찰학교 동기 캐릭터를 최대 1장 선택하세요.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_zone","to":"remove_area","from":"seen","order":"preserve","selectedVariable":"selected"}],"cardIds":["1124"],"trigger":{"event":"player.turn_ended","timing":"after"},"effectId":"card-1124-end-turn-search-police-academy","cardNameJa":"諸伏景光","cardNameKo":"모로후시 히로미츠","conditions":[{"fact":"player.field.has_card_name","value":"降谷零","operator":"equals"}]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"ap_current","value":8000,"operator":"less_than_or_equal"}]},"prompt":"리무브할 AP 8000 이하 상대 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"targetOwner":"opponent"}],"cardIds":["1124"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1124-on-enter-remove-ap8000","cardNameJa":"諸伏景光","cardNameKo":"모로후시 히로미츠","conditions":[{"fact":"player.partner.color","value":"yellow","operator":"equals"}]},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"cardIds":["1134"],"trigger":{"event":"evidence.card_removed","scope":"field_watch","timing":"after"},"effectId":"card-1134-hirameki-draw-one","cardNameJa":"松田陣平","cardNameKo":"마츠다 진페이","conditions":[]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"hand","when":{"fact":"player.hand.count","value":0,"operator":"greater_than"},"prompt":"사건이 해결편이 되었으므로 리무브할 손패 1장을 선택하세요.","saveAs":"hand_to_remove","optional":true},{"op":"move_cards","to":"remove_area","from":"hand_to_remove","when":{"fact":"vars.hand_to_remove.count","value":0,"operator":"greater_than"}}],"cardIds":["1139"],"trigger":{"event":"case.solution_entered","timing":"after"},"effectId":"card-1139-case-solution-discard-hand","cardNameJa":"帰らざる刑事","cardNameKo":"돌아오지 않는 형사","conditions":[]},{"steps":[{"op":"select_cards","max":3,"min":3,"from":"evidence_area","filter":{"field":"face_up","value":false,"operator":"equals"},"prompt":"앞면으로 뒤집을 뒷면 증거 3장을 선택하세요.","saveAs":"evidence_to_flip","optional":false},{"op":"flip_evidence","from":"vars.evidence_to_flip","count":3},{"op":"select_cards","max":1,"min":0,"from":"field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"card_name","value":"松田陣平","operator":"name_matches"}]},"prompt":"자신의 현장에서 마츠다 진페이를 최대 1장 선택해 앞면 증거로 얻습니다.","saveAs":"matsuda","optional":true,"targetController":"self"},{"op":"move_cards","to":"evidence_area","from":"matsuda","when":{"fact":"vars.matsuda.count","value":0,"operator":"greater_than"},"faceUp":true}],"cardIds":["1139"],"trigger":{"event":"case.activated_ability","timing":"after"},"effectId":"card-1139-returning-detective-case-effect","cardNameJa":"帰らざる刑事","cardNameKo":"돌아오지 않는 형사","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"player.file.count","value":5,"operator":"greater_than_or_equal"},{"fact":"player.evidence.facedown_count","value":3,"operator":"greater_than_or_equal"},{"fact":"player.field.has_card_name","value":"松田陣平","operator":"equals"}],"activationLabelKo":"뒷면 증거 3장 공개 · 마츠다 진페이 1장을 증거로 획득"},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"peek_top_cards","count":3,"saveAs":"cost_cards","allowFewer":false},{"op":"move_cards","to":"remove_area","from":"cost_cards"},{"op":"filter_cards","from":"cost_cards","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"trait","value":"FBI","operator":"has_trait"}]},"saveAs":"fbi_costs"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","when":{"fact":"vars.fbi_costs.count","value":2,"operator":"greater_than_or_equal"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"}]},"prompt":"비용으로 FBI 캐릭터 2장 이상을 리무브했다면, 레벨 7 이하 캐릭터를 최대 1장 리무브할 수 있습니다.","saveAs":"removed_target","optional":true},{"op":"move_cards","to":"remove_area","from":"removed_target","when":{"fact":"vars.removed_target.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"턴 종료 시까지 레벨을 1 낮출 상대 캐릭터를 최대 1장 선택하세요.","saveAs":"level_target","optional":true},{"op":"modify_stat","stat":"level","when":{"fact":"vars.level_target.count","value":0,"operator":"greater_than"},"amount":-1,"target":"vars.level_target","duration":"turn_end","stacking":"additive"}],"cardIds":["1161"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1161-activated-deck-three-fbi-two-remove-and-level-down","cardNameJa":"ジョディ・スターリング","cardNameKo":"조디 스털링","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"source.is_active","value":true,"operator":"equals"},{"fact":"player.deck.count","value":3,"operator":"greater_than_or_equal"}],"oncePerTurn":true,"reviewNotes":{"sourceText":"【パートナー赤】【宣言】【ターン1】【スリープ】〚デッキのカードを上から3枚リムーブする〛：このコストによって〚特徴［FBI］〛のキャラが2枚以上リムーブされた場合、レベル7以下のキャラを1枚まで選び、リムーブする。相手の現場にいるキャラを1枚まで選び、ターン終了時までレベル－1する。"},"activationLabelKo":"덱 위 3장 리무브 후 캐릭터 효과"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"card_name","value":"工藤優作","operator":"name_matches"}]},"prompt":"인연 조건을 대신 만족시킬 쿠도 유사쿠를 최대 1장 선택하세요.","saveAs":"target","optional":true,"targetController":"self"},{"op":"grant_bond_alias","name":"*","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"},"target":"vars.target","duration":"turn_end"}],"cardIds":["1166"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1166-activated-bond-alias","cardNameJa":"工藤有希子","cardNameKo":"쿠도 유키코","conditions":[{"fact":"player.field.has_card_name","value":"工藤優作","operator":"equals"}],"oncePerTurn":true,"activationLabelKo":"턴당 1회 · 선택한 쿠도 유사쿠의 인연 조건 대체"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"ap_current","value":8000,"operator":"less_than_or_equal"}]},"prompt":"AP 8000 이하의 캐릭터를 최대 1장 선택해 리무브합니다.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1166"],"trigger":{"event":"character.entered_field","scope":"field_watch","timing":"after"},"effectId":"card-1166-on-yusaku-enter-remove-ap8k","cardNameJa":"工藤有希子","cardNameKo":"쿠도 유키코","conditions":[{"fact":"player.partner.color","value":"white","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"entry.source.card_name","value":"工藤優作","operator":"name_matches"}],"oncePerTurn":true,"activationLabelKo":"턴당 1회 · 쿠도 유사쿠 등장 시 AP 8000 이하 리무브"},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"ap_current","value":8000,"operator":"less_than_or_equal"}]},"prompt":"AP 8000 이하 캐릭터를 최대 1장 선택해 리무브합니다.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1170"],"trigger":{"event":"character.entered_field","scope":"field_watch","timing":"after"},"effectId":"card-1170-on-enter-level5-blue-white-remove-ap8000","cardNameJa":"江戸川コナン","cardNameKo":"에도가와 코난","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"entry.source.level","value":5,"operator":"greater_than_or_equal"},{"fact":"entry.source.color","value":["blue","white"],"operator":"in"},{"fact":"entry.source.card_id","value":"1170","operator":"not_equals"}],"oncePerTurn":true},{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"코난이 자신의 효과로 리무브되었습니다. 뒷면 증거 1장을 앞면으로 뒤집고 레벨 2 이하 청/백 캐릭터를 슬립 상태로 등장시킬까요?","saveAs":"flip_choice","choices":["yes","no"],"reactionId":"b11002p-flip-and-deploy"},{"op":"select_cards","max":1,"min":1,"from":"evidence_area","when":{"fact":"vars.flip_choice","value":"yes","operator":"equals"},"filter":{"field":"face_up","value":false,"operator":"equals"},"prompt":"앞면으로 뒤집을 뒷면 증거 1장을 선택하세요.","saveAs":"evidence","optional":false},{"op":"flip_evidence","from":"vars.evidence","when":{"fact":"vars.flip_choice","value":"yes","operator":"equals"},"count":1},{"op":"select_cards","max":1,"min":0,"from":"remove_area","when":{"fact":"vars.flip_choice","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":2,"operator":"less_than_or_equal"},{"anyOf":[{"field":"color","value":"blue","operator":"equals"},{"field":"color","value":"white","operator":"equals"}]}]},"prompt":"리무브 에이리어에서 레벨 2 이하 청/백 캐릭터를 최대 1장 선택하세요.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"rested":true,"entryMethod":"character_ability"}],"cardIds":["1170"],"trigger":{"event":"character.removed_from_field","timing":"after"},"effectId":"card-1170-removed-by-own-effect-flip-and-deploy","cardNameJa":"江戸川コナン","cardNameKo":"에도가와 코난","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"game.total_evidence_count","value":5,"operator":"greater_than_or_equal"},{"fact":"event.removed_by_controller","value":true,"operator":"equals"},{"fact":"player.evidence.facedown_count","value":1,"operator":"greater_than_or_equal"}]},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","displayNameKo":"돌격"}],"cardIds":["1172"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-1172-continuous-partner-blue-charge","cardNameJa":"工藤新一","cardNameKo":"쿠도 신이치","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"},{"fact":"player.partner.color","value":"blue","operator":"equals"}],"continuous":true},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"remove_area","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":2,"operator":"less_than_or_equal"},{"field":"card_name","value":"毛利蘭","operator":"name_matches"}]},"prompt":"리무브 에이리어에서 레벨 2 이하 모리 란을 최대 1장 선택해 슬립 상태로 등장시킵니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"rested":true,"entryMethod":"character_ability"},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"allOf":[{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},{"fact":"game.total_evidence_count","value":4,"operator":"less_than_or_equal"},{"fact":"player.hand.count","value":0,"operator":"greater_than"}]},"prompt":"양쪽의 증거 합계가 4 이하이므로 손패 1장을 리무브합니다.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.hand_cost.count","value":0,"operator":"greater_than"}}],"cardIds":["1172"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1172-on-enter-deploy-mouri-ran","cardNameJa":"工藤新一","cardNameKo":"쿠도 신이치","conditions":[{"fact":"player.field.count_matching_trait","trait":"探偵","value":1,"operator":"greater_than_or_equal","excludeSource":true}]},{"steps":[{"op":"set_continuous_stat","stat":"ap","amount":3000,"target":"source_character","duration":"while_condition_true","modifierId":"b11005p-case-evidence-ap"}],"cardIds":["1173"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-1173-continuous-case-evidence-ap-plus-3000","cardNameJa":"毛利蘭","cardNameKo":"모리 란","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"game.total_evidence_count","value":5,"operator":"greater_than_or_equal"}],"continuous":true},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","displayNameKo":"돌격"}],"cardIds":["1173"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-1173-continuous-partner-blue-charge","cardNameJa":"毛利蘭","cardNameKo":"모리 란","conditions":[{"fact":"player.partner.color","value":"blue","operator":"equals"}],"continuous":true},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"cardIds":["1173"],"trigger":{"event":"evidence.card_removed","scope":"field_watch","timing":"after"},"effectId":"card-1173-hirameki-draw-on-opponent-evidence-removed","cardNameJa":"毛利蘭","cardNameKo":"모리 란","conditions":[]},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"player.hand.count","value":0,"operator":"greater_than"},"prompt":"손패에서 리무브할 카드 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost"}],"cardIds":["1183"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1183-on-enter-draw-and-discard","cardNameJa":"毛利蘭","cardNameKo":"모리 란","conditions":[{"fact":"player.field.has_card_name","value":"工藤新一","operator":"name_matches"}]},{"steps":[{"op":"draw_cards","count":2,"destination":"hand"},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"player.hand.count","value":0,"operator":"greater_than"},"prompt":"리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost"},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":{"fact":"player.file.count"},"operator":"less_than_or_equal"},{"anyOf":[{"field":"color","value":"blue","operator":"equals"},{"field":"color","value":"white","operator":"equals"}]}]},"prompt":"손패에서 파일 수 이하 레벨의 청/백 캐릭터를 최대 1장 선택해 등장시킬 수 있습니다.","saveAs":"deployment","optional":true},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"event_effect"}],"cardIds":["1184"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-1184-event-draw-discard-deploy-blue-white","cardNameJa":"「お前を巨匠にしてやるよ怪盗キッド…監獄という墓場に入れてな…」","cardNameKo":"“너를 거장으로 만들어 주마, 괴도 키드… 감옥이라는 무덤에 처넣어서 말이야…”","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"},{"fact":"player.partner.color","value":"blue","operator":"equals"}]},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":1,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"status","value":"rested","operator":"equals"}]},"prompt":"컨택할 상대의 슬립 상태 캐릭터를 선택하세요.","saveAs":"contact_target","optional":false},{"op":"start_contact","target":"vars.contact_target","allowNewlyPlayed":false,"allowActiveTarget":false}],"cardIds":["1197"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1197-activated-contact-opponent-rested","cardNameJa":"怪盗キッド","cardNameKo":"괴도 키드","conditions":[],"activationLabelKo":"상대 슬립 캐릭터에 컨택"},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"hand","prompt":"비용으로 리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost"},{"op":"ready_source_character"},{"op":"modify_stat","stat":"ap","amount":-2000,"target":"source_character","duration":"turn_end","stacking":"add"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"is_active","operator":"equals","value":true}]},"prompt":"슬립시킬 캐릭터를 최대 1장 선택하세요.","saveAs":"rest_target","optional":true},{"op":"rest_cards","when":{"fact":"vars.rest_target.count","value":0,"operator":"greater_than"},"target":"vars.rest_target"}],"cardIds":["1197"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1197-activated-ready-ap-minus2000-and-rest-character","cardNameJa":"怪盗キッド","cardNameKo":"괴도 키드","conditions":[{"fact":"game.total_evidence_count","value":5,"operator":"greater_than_or_equal"},{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"}],"oncePerTurn":true,"activationLabelKo":"턴당 1회 · 손패 1장 리무브 후 액티브, AP −2000 및 캐릭터 슬립"},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"reveal_cards","to":["opponent"],"from":"seen","awaitAcknowledgement":true},{"op":"filter_cards","from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"anyOf":[{"field":"trait","value":"高校生","operator":"has_trait"},{"field":"trait","value":"怪盗","operator":"has_trait"}]}]},"saveAs":"eligible_trait"},{"op":"select_cards","max":1,"min":1,"from":"seen","when":{"fact":"vars.seen.count","value":0,"operator":"greater_than"},"prompt":"공개한 카드 3장 중 손패에 넣을 카드 1장을 반드시 선택하세요.","saveAs":"to_hand","optional":false},{"op":"move_cards","to":"hand","from":"to_hand"},{"op":"select_cards","max":1,"min":1,"from":"seen","when":{"allOf":[{"fact":"vars.seen.count","value":1,"operator":"greater_than"},{"fact":"vars.to_hand.count","value":0,"operator":"greater_than"}]},"filter":{"field":"instance_id","value":{"fact":"vars.to_hand.0.card.instance_id"},"operator":"not_equals"},"prompt":"손패에 넣은 카드와 다른 카드 1장을 리무브 에이리어로 반드시 선택하세요.","saveAs":"to_remove","optional":false},{"op":"move_cards","to":"remove_area","from":"to_remove"},{"op":"move_unselected_to_deck_bottom","from":"seen","order":"player_choice","selectedVariables":["to_hand","to_remove"]},{"op":"select_cards","max":1,"min":0,"from":"hand","when":{"fact":"vars.eligible_trait.count","value":0,"operator":"equals"},"prompt":"공개된 카드 중 [고등학생] 또는 [괴도] 캐릭터가 없으므로 손패 1장을 리무브할 수 있습니다.","saveAs":"hand_cost","optional":true},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.eligible_trait.count","value":0,"operator":"equals"}}],"cardIds":["1209"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1209-on-enter-reveal-three-hand-remove","cardNameJa":"鈴木園子","cardNameKo":"스즈키 소노코","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"}]},{"steps":[{"op":"draw_cards","count":2,"amount":2,"destination":"hand"},{"op":"select_cards","max":2,"min":2,"from":"hand","prompt":"리무브할 손패 2장을 선택하세요.","saveAs":"hand_to_remove","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_to_remove"},{"op":"select_cards","max":1,"min":0,"from":"remove_area","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"},{"anyOf":[{"field":"color","value":"blue","operator":"equals"},{"field":"color","value":"white","operator":"equals"}]}]},"prompt":"리무브 에이리어에서 등장시킬 레벨 7 이하 청/백 캐릭터를 최대 1장 선택하세요.","saveAs":"character_to_field","optional":true},{"op":"move_cards","to":"field","from":"character_to_field","when":{"fact":"vars.character_to_field.count","value":0,"operator":"greater_than"},"entryMethod":"event_effect"}],"cardIds":["1215"],"trigger":{"event":"event.played","timing":"after"},"effectId":"card-1215-on-play-detective-kid-cycle","cardNameJa":"探偵はその痕跡を見てあれこれ難癖をつける……単なる批評家にすぎないと？","cardNameKo":"탐정은 그 흔적을 보고 이래저래 트집을 잡는…… 단순한 비평가에 지나지 않는다고?","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"},{"fact":"player.partner.color","value":"white","operator":"equals"}],"reviewNotes":{"rationale":"사건의 특성은 현재 사건 규칙 코드 conan_vs_kid_1261로 판별한다. 드로우 뒤 손패 2장을 리무브하고, 방금 리무브한 카드도 포함한 리무브 에이리어에서 적격 청/백 캐릭터를 선택해 등장시킨다.","sourceText":"사건의 특징에 [탐정 VS 괴도]가 있고 파트너 카드의 색상이 백일 경우, 덱에서 카드 2장을 뽑고 손패에서 카드 2장을 리무브한다. 이어서 리무브 에이리어의 레벨 7 이하 청/백 캐릭터를 최대 1장 선택해 등장시킬 수 있다."}},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"덱 아래로 돌려보낼 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"deck_bottom","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1258"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1258-activated-return-character-to-deck-bottom","cardNameJa":"江戸川コナン＆怪盗キッド","cardNameKo":"에도가와 코난&괴도 키드","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"}],"oncePerTurn":true,"activationLabelKo":"탐정 VS 괴도 · 캐릭터를 덱 아래로 이동"},{"steps":[{"op":"draw_cards","count":2,"destination":"hand"},{"op":"select_cards","max":2,"min":2,"from":"hand","prompt":"손패 2장을 리무브하세요.","saveAs":"discard_two","optional":false},{"op":"move_cards","to":"remove_area","from":"discard_two"}],"cardIds":["1258"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1258-on-enter-total-evidence-five-draw-discard","cardNameJa":"江戸川コナン＆怪盗キッド","cardNameKo":"에도가와 코난&괴도 키드","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"},{"fact":"game.total_evidence_count","value":5,"operator":"greater_than_or_equal"}]},{"steps":[{"op":"offer_reaction","when":{"fact":"player.hand.count","value":0,"operator":"greater_than"},"actor":"controller","prompt":"손패 1장을 리무브하고 증거 1장을 얻을까요?","saveAs":"gain_evidence_choice","choices":["yes","no"],"reactionId":"b11095p-low-evidence-draw"},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"vars.gain_evidence_choice","value":"yes","operator":"equals"},"prompt":"리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.gain_evidence_choice","value":"yes","operator":"equals"}},{"op":"gain_evidence","when":{"allOf":[{"fact":"vars.gain_evidence_choice","value":"yes","operator":"equals"},{"fact":"vars.hand_cost.count","value":0,"operator":"greater_than"}]},"count":1}],"cardIds":["1258"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1258-on-enter-total-evidence-four-or-less-may-discard-for-evidence","cardNameJa":"江戸川コナン＆怪盗キッド","cardNameKo":"에도가와 코난&괴도 키드","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"},{"fact":"game.total_evidence_count","value":4,"operator":"less_than_or_equal"}]},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"player.hand.count","value":5,"operator":"greater_than_or_equal"},"prompt":"손패가 5장 이상이므로 리무브할 손패 1장을 선택하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.hand_cost.count","value":0,"operator":"greater_than"}}],"cardIds":["1258"],"trigger":{"event":"player.turn_ended","scope":"field_watch","timing":"after"},"effectId":"card-1258-turn-end-draw-discard-if-five","cardNameJa":"江戸川コナン＆怪盗キッド","cardNameKo":"에도가와 코난&괴도 키드","conditions":[],"allowPartnerArea":true},{"steps":[{"op":"win_game"}],"cardIds":["1258"],"trigger":{"event":"player.turn_ended","scope":"field_watch","timing":"after"},"effectId":"card-1258-win-at-nine-evidence-turn-end","cardNameJa":"江戸川コナン＆怪盗キッド","cardNameKo":"에도가와 코난&괴도 키드","conditions":[{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"},{"fact":"player.evidence.count","value":9,"operator":"greater_than_or_equal"}]},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"hand","when":{"fact":"player.hand.count","value":0,"operator":"greater_than"},"prompt":"사건이 해결편이 되었으므로 리무브할 손패 1장을 선택하세요.","saveAs":"hand_to_remove","optional":true},{"op":"move_cards","to":"remove_area","from":"hand_to_remove","when":{"fact":"vars.hand_to_remove.count","value":0,"operator":"greater_than"}}],"cardIds":["1261"],"trigger":{"event":"case.solution_entered","timing":"after"},"effectId":"card-1261-case-solution-discard-hand","cardNameJa":"コナンVS怪盗キッド","cardNameKo":"코난 VS 괴도 키드","conditions":[]},{"steps":[{"op":"select_cards","max":2,"min":2,"from":"evidence_area","filter":{"field":"face_up","value":false,"operator":"equals"},"prompt":"앞면으로 뒤집을 뒷면 증거 2장을 선택하세요.","saveAs":"evidence_to_flip","optional":false},{"op":"flip_evidence","from":"vars.evidence_to_flip","count":2},{"op":"select_cards","max":1,"min":1,"from":"field","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"리무브할 자신의 현장 캐릭터 1장을 선택하세요.","saveAs":"own_character","optional":false,"targetController":"self"},{"op":"move_cards","to":"remove_area","from":"own_character"},{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"status","value":"rested","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"},{"field":"rarity","value":"MR","operator":"not_equals"},{"field":"rarity","value":"MRP","operator":"not_equals"}]},"prompt":"상대 현장에서 레벨 7 이하 슬립 상태의 MR/MRP가 아닌 캐릭터를 최대 1장 선택해 손패로 돌립니다.","saveAs":"returned","optional":true},{"op":"move_cards","to":"hand","from":"returned","when":{"fact":"vars.returned.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":1,"min":1,"from":"opponent_hand","when":{"allOf":[{"fact":"opponent.hand.count","value":0,"operator":"greater_than"}]},"prompt":"상대는 손패 1장을 리무브해야 합니다.","saveAs":"opponent_first_discard","chooser":"opponent","optional":false},{"op":"move_cards","to":"remove_area","from":"opponent_first_discard","when":{"fact":"vars.opponent_first_discard.count","value":0,"operator":"greater_than"}},{"op":"select_cards","max":1,"min":1,"from":"opponent_hand","when":{"allOf":[{"fact":"vars.returned.count","value":0,"operator":"greater_than"},{"fact":"vars.opponent_first_discard.0.card.card_id","value":{"fact":"vars.returned.0.card.card_id"},"operator":"not_equals"},{"fact":"opponent.hand.count","value":0,"operator":"greater_than"}]},"prompt":"리무브한 카드의 ID가 되돌린 캐릭터와 달라 추가 손패 1장을 리무브합니다.","saveAs":"opponent_second_discard","chooser":"opponent","optional":false},{"op":"move_cards","to":"remove_area","from":"opponent_second_discard","when":{"fact":"vars.opponent_second_discard.count","value":0,"operator":"greater_than"}}],"cardIds":["1261"],"trigger":{"event":"case.activated_ability","timing":"after"},"effectId":"card-1261-conan-vs-kid-case-effect","cardNameJa":"コナンVS怪盗キッド","cardNameKo":"코난 VS 괴도 키드","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"player.event.has_detective_vs_kid_trait","value":true,"operator":"equals"},{"fact":"player.partner.color","value":["blue","white"],"operator":"in"},{"fact":"player.evidence.facedown_count","value":2,"operator":"greater_than_or_equal"},{"fact":"player.field.character_count","value":1,"operator":"greater_than_or_equal"}],"activationLabelKo":"뒷면 증거 2장 공개 · 캐릭터 리무브 및 상대 손패 리무브"},{"effectId":"card-0652-enter-swap-evidence-hand","cardIds":["0652"],"cardNameJa":"ヘビ男","cardNameKo":"뱀남자","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[],"steps":[{"op":"select_cards","from":"evidence_area","min":0,"max":1,"optional":true,"saveAs":"evidence","prompt":"자신의 증거에서 패에 추가할 카드 1장을 선택할 수 있습니다."},{"op":"move_cards","from":"evidence","to":"hand","when":{"fact":"vars.evidence.count","operator":"greater_than","value":0}},{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"face_down_evidence","when":{"fact":"vars.evidence.count","operator":"greater_than","value":0},"prompt":"패에서 뒷면으로 증거 에이리어에 놓을 카드 1장을 선택하세요."},{"op":"move_cards","from":"face_down_evidence","to":"evidence_area","faceUp":false,"when":{"fact":"vars.evidence.count","operator":"greater_than","value":0}}],"reviewNotes":{"sourceText":"【登場時】自分の証拠を1つ選び、手札に加えてもよい。そうした場合、手札から1枚を裏向きで証拠にする。","interpretation":"증거 1장을 패에 넣었을 때에만 손패 1장을 뒷면 증거로 둡니다."}},{"effectId":"card-0652-hirameki-rest-character","cardIds":["0652"],"cardNameJa":"ヘビ男","cardNameKo":"뱀남자","trigger":{"event":"evidence.card_removed","timing":"after"},"conditions":[],"steps":[{"op":"select_cards","from":"both_fields","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"is_active","operator":"equals","value":true}]},"prompt":"슬립시킬 캐릭터를 최대 1장 선택하세요."},{"op":"rest_cards","target":"vars.target","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"reviewNotes":{"sourceText":"【ヒラメキ】キャラを1体まで選び、レストする。","interpretation":"뱀남자 카드가 증거에서 리무브될 때 발동하는 히라메키입니다."}},{"effectId":"card-0661-contact-remove-draw","cardIds":["0661"],"cardNameJa":"鬼丸猛","cardNameKo":"오니마루 타케시","trigger":{"event":"character.contact_removed_opponent","timing":"after"},"conditions":[],"steps":[{"op":"draw_cards","destination":"hand","count":1}],"reviewNotes":{"sourceText":"相手の現場のキャラがこのキャラとのコンタクトによってリムーブされたとき、カードを1枚引く。"}},{"effectId":"card-0661-event-action-opponent-discards","cardIds":["0661"],"cardNameJa":"鬼丸猛","cardNameKo":"오니마루 타케시","trigger":{"event":"character.acted","timing":"after"},"conditions":[{"fact":"entry.action_type","operator":"equals","value":"investigate"}],"steps":[{"op":"select_cards","from":"opponent_hand","targetController":"opponent","chooser":"opponent","min":1,"max":1,"optional":false,"saveAs":"opponent_discard","prompt":"오니마루 타케시의 사건 액션으로 증거를 얻었습니다. 손패 1장을 선택해 리무브하세요."},{"op":"move_cards","from":"opponent_discard","to":"remove_area"}],"reviewNotes":{"sourceText":"このキャラのアクション【事件】で証拠を得たとき、相手は手札を1枚リムーブする。","interpretation":"【事件】 액션은 조사(investigate)로 기록하고, 리무브할 손패는 상대가 직접 선택합니다."}},{"effectId":"card-0860-enter-search-green-event","cardIds":["0860"],"cardNameJa":"遠山和葉","cardNameKo":"토야마 카즈하","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[],"steps":[{"op":"peek_top_cards","count":4,"allowFewer":true,"saveAs":"seen"},{"op":"select_cards","from":"seen","min":0,"max":1,"optional":true,"saveAs":"chosen_event","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"event"},{"field":"color","operator":"equals","value":"green"}]},"prompt":"공개해 패에 추가할 녹색 이벤트를 최대 1장 선택하세요."},{"op":"reveal_cards","from":"chosen_event","to":["all"],"awaitAcknowledgement":true,"when":{"fact":"vars.chosen_event.count","operator":"greater_than","value":0}},{"op":"move_cards","from":"chosen_event","to":"hand","when":{"fact":"vars.chosen_event.count","operator":"greater_than","value":0}},{"op":"move_unselected_to_deck_bottom","from":"seen","selectedVariable":"chosen_event","order":"player_choice","orderPrompt":"나머지 카드를 덱 아래에 둘 순서를 정하세요."},{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","when":{"fact":"vars.chosen_event.count","operator":"greater_than","value":0},"prompt":"이벤트를 패에 추가했다면, 리무브할 손패 1장을 선택하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.chosen_event.count","operator":"greater_than","value":0}}],"reviewNotes":{"sourceText":"【登場時】自分のデッキの上から4枚を見る。その中から【緑】のイベントを1枚まで公開して手札に加え、残りを好きな順番でデッキの下に置く。手札に加えた場合、手札を1枚リムーブする。"}},{"effectId":"card-0860-after-own-green-event-resolves-remove-character","cardIds":["0860"],"cardNameJa":"遠山和葉","cardNameKo":"토야마 카즈하","trigger":{"event":"event.resolved","timing":"after","scope":"field_watch"},"conditions":[{"fact":"entry.source.card_type","operator":"equals","value":"event"},{"fact":"entry.source.color","operator":"equals","value":"green"},{"fact":"entry.controller_is_source_controller","operator":"equals","value":true}],"steps":[{"op":"select_cards","from":"opponent_field","targetController":"opponent","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"less_than_or_equal","value":8000}]},"prompt":"AP 8000 이하인 상대 캐릭터를 최대 1장 선택해 리무브하세요."},{"op":"move_cards","from":"target","to":"remove_area","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"oncePerTurn":true,"reviewNotes":{"sourceText":"【自分のターン中】【ターン1】自分が【緑】のイベントを使用したとき、AP8000以下のキャラを1体まで選び、リムーブする。（イベントを解決した後にキャラを選ぶ）"}},{"effectId":"card-0861-continuous-kazuha-bond-ap-plus-2000","cardIds":["0861"],"cardNameJa":"服部平次","cardNameKo":"핫토리 헤이지","trigger":{"event":"continuous.recalculate","timing":"continuous"},"conditions":[{"fact":"player.field.has_card_name","operator":"equals","value":"遠山和葉"},{"fact":"turn.is_source_controller_turn","operator":"equals","value":true}],"steps":[{"op":"set_continuous_stat","target":"source_character","stat":"ap","amount":2000,"modifierId":"card-0861-kazuha-bond-turn-ap","duration":"while_condition_true"}],"continuous":true,"reviewNotes":{"sourceText":"【絆：遠山和葉】【自分のターン中】AP＋2000"}},{"effectId":"card-0861-hirameki-recover-heiji","cardIds":["0861"],"cardNameJa":"服部平次","cardNameKo":"핫토리 헤이지","trigger":{"event":"evidence.card_removed","timing":"after"},"conditions":[],"steps":[{"op":"select_cards","from":"remove_area","min":0,"max":1,"optional":true,"saveAs":"heiji","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"card_name","operator":"name_matches","value":"服部平次"}]},"prompt":"리무브 에이리어에서 핫토리 헤이지를 최대 1장 선택해 패에 추가하세요."},{"op":"move_cards","from":"heiji","to":"hand","when":{"fact":"vars.heiji.count","operator":"greater_than","value":0}}],"reviewNotes":{"sourceText":"【ヒラメキ】自分のリムーブエリアにある《服部平次》を1枚まで手札に加える。"}},{"effectId":"card-0404-solution-enter-remove-rested-opponent-level7","cardIds":["0404"],"cardNameJa":"服部平次","cardNameKo":"핫토리 헤이지","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[{"fact":"player.case_phase","operator":"equals","value":"solution"}],"steps":[{"op":"filter_cards","from":"opponent_field","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"status","operator":"in","value":["rested","stunned"]}]},"saveAs":"opponent_rest_or_stun"},{"op":"select_cards","from":"opponent_field","targetController":"opponent","min":0,"max":1,"optional":true,"saveAs":"target","when":{"fact":"vars.opponent_rest_or_stun.count","operator":"greater_than_or_equal","value":2},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"status","operator":"equals","value":"rested"},{"field":"level","operator":"less_than_or_equal","value":7}]},"prompt":"상대 현장에 슬립/스턴 캐릭터가 합계 2장 이상 있습니다. 레벨 7 이하 슬립 캐릭터를 최대 1장 선택해 리무브하세요."},{"op":"move_cards","from":"target","to":"remove_area","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"reviewNotes":{"sourceText":"【解決編】【登場時】相手の現場にレストまたはスタン状態のキャラが合計2体以上いる場合、レベル7以下のレスト状態のキャラを1体まで選び、リムーブする。"}},{"effectId":"card-1090-enter-rest-recover-green-event","cardIds":["1090"],"cardNameJa":"国末照明","cardNameKo":"쿠니스에 테루아키","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[{"anyOf":[{"fact":"player.field.has_card_name","operator":"equals","value":"服部平次"},{"fact":"player.field.has_card_name","operator":"equals","value":"遠山和葉"}]}],"steps":[{"op":"filter_cards","from":"remove_area","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"event"},{"field":"color","operator":"equals","value":"green"}]},"saveAs":"available_events"},{"op":"offer_reaction","actor":"controller","choices":["yes","no"],"reactionId":"b10029-rest-to-recover-event","saveAs":"recover_choice","prompt":"자신의 현장에 핫토리 헤이지 또는 토야마 카즈하가 있습니다. 쿠니스에 테루아키를 슬립시켜 리무브 에이리어의 녹색 이벤트를 회수할까요?","when":{"fact":"vars.available_events.count","operator":"greater_than","value":0}},{"op":"pay_cost","cost":"sleep_source_character","when":{"fact":"vars.recover_choice","operator":"equals","value":"yes"}},{"op":"select_cards","from":"remove_area","min":1,"max":1,"optional":false,"saveAs":"event_to_hand","when":{"fact":"vars.recover_choice","operator":"equals","value":"yes"},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"event"},{"field":"color","operator":"equals","value":"green"}]},"prompt":"패에 추가할 녹색 이벤트 1장을 선택하세요."},{"op":"move_cards","from":"event_to_hand","to":"hand","when":{"fact":"vars.recover_choice","operator":"equals","value":"yes"}}],"reviewNotes":{"sourceText":"【登場時】自分の現場に《服部平次》または《遠山和葉》がいる場合、このキャラをレストにしてもよい。そうした場合、自分のリムーブエリアにある【緑】のイベントを1枚まで手札に加える。"}},{"effectId":"card-0427-solution-event-remove-ap-high-and-low","cardIds":["0427"],"cardNameJa":"「後ろの女に一言遺したろ思てなァ…」","cardNameKo":"뒤에 있는 여자에게 한마디 남길까 생각했지…","trigger":{"event":"event.played","timing":"after"},"conditions":[{"fact":"player.partner.color","operator":"equals","value":"green"},{"fact":"player.case_phase","operator":"equals","value":"solution"},{"fact":"player.file.count","operator":"less_than_or_equal","value":5}],"steps":[{"op":"select_cards","from":"opponent_field","targetController":"opponent","min":1,"max":1,"optional":false,"saveAs":"high_ap","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"greater_than_or_equal","value":7000}]},"prompt":"상대 현장에서 AP 7000 이상 캐릭터 1장을 선택하세요."},{"op":"select_cards","from":"opponent_field","targetController":"opponent","min":1,"max":1,"optional":false,"saveAs":"low_ap","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"less_than_or_equal","value":5000}]},"prompt":"상대 현장에서 AP 5000 이하 캐릭터 1장을 선택하세요."},{"op":"move_cards","from":"high_ap","to":"remove_area"},{"op":"move_cards","from":"low_ap","to":"remove_area"}],"reviewNotes":{"sourceText":"このイベントは自分のファイルエリアのカードが5枚以下のときに使用できる。【パートナー緑】【解決編】AP7000以上のキャラ1体とAP5000以下のキャラ1体を選び、リムーブする。"}},{"effectId":"card-0729-event-remove-top-three-deploy-level6","cardIds":["0729"],"cardNameJa":"「助けて平次ィ!!!」","cardNameKo":"도와줘, 헤이지!!!","trigger":{"event":"event.played","timing":"after"},"conditions":[],"steps":[{"op":"peek_top_cards","count":3,"allowFewer":false,"saveAs":"top_three","when":{"fact":"player.deck.count","operator":"greater_than_or_equal","value":3}},{"op":"move_cards","from":"top_three","to":"remove_area","when":{"fact":"vars.top_three.count","operator":"greater_than_or_equal","value":3}},{"op":"select_cards","from":"remove_area","min":0,"max":1,"optional":true,"saveAs":"deployment","when":{"fact":"vars.top_three.count","operator":"greater_than_or_equal","value":3},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"level","operator":"less_than_or_equal","value":6}]},"prompt":"리무브 에이리어에서 레벨 6 이하 캐릭터를 최대 1장 선택해 등장시킬 수 있습니다."},{"op":"move_cards","from":"deployment","to":"field","when":{"allOf":[{"fact":"vars.top_three.count","operator":"greater_than_or_equal","value":3},{"fact":"vars.deployment.count","operator":"greater_than","value":0}]},"entryMethod":"event_effect"}],"reviewNotes":{"sourceText":"自分のデッキの上から3枚をリムーブしてもよい。そうした場合、自分のリムーブエリアにあるレベル6以下のキャラを1体まで選び、登場させる。"}},{"effectId":"card-0666-case-solution-enter-discard-hand","cardIds":["0666"],"cardNameJa":"恋と推理の剣道大会","cardNameKo":"사랑과 추리의 검도 대회","trigger":{"event":"case.solution_entered","timing":"after"},"conditions":[],"steps":[{"op":"select_cards","from":"hand","min":0,"max":1,"optional":true,"saveAs":"hand_cost","prompt":"사건이 해결편으로 넘어갔습니다. 리무브할 손패 1장을 선택하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.hand_cost.count","operator":"greater_than","value":0}}],"reviewNotes":{"sourceText":"この事件が解決編になったとき、自分は手札を1枚リムーブする。"}},{"effectId":"card-0666-case-solution-flip-two-search-heiji-kazuha","cardIds":["0666"],"cardNameJa":"恋と推理の剣道大会","cardNameKo":"사랑과 추리의 검도 대회","trigger":{"event":"case.activated_ability","timing":"after"},"conditions":[{"anyOf":[{"fact":"player.field.has_card_name","operator":"equals","value":"服部平次"},{"fact":"player.field.has_card_name","operator":"equals","value":"遠山和葉"}]}],"steps":[{"op":"select_cards","from":"evidence_area","min":2,"max":2,"optional":false,"saveAs":"evidence_to_flip","filter":{"field":"face_up","operator":"equals","value":false},"prompt":"뒷면 증거 2장을 선택해 앞면으로 뒤집으세요."},{"op":"flip_evidence","from":"vars.evidence_to_flip","count":2},{"op":"peek_top_cards","count":3,"allowFewer":true,"saveAs":"seen"},{"op":"select_cards","from":"seen","min":0,"max":1,"optional":true,"saveAs":"chosen","filter":{"anyOf":[{"field":"card_name","operator":"name_matches","value":"服部平次"},{"field":"card_name","operator":"name_matches","value":"遠山和葉"}]},"prompt":"공개해 패에 추가할 핫토리 헤이지 또는 토야마 카즈하를 최대 1장 선택하세요."},{"op":"reveal_cards","from":"chosen","to":["all"],"awaitAcknowledgement":true,"when":{"fact":"vars.chosen.count","operator":"greater_than","value":0}},{"op":"move_cards","from":"chosen","to":"hand","when":{"fact":"vars.chosen.count","operator":"greater_than","value":0}},{"op":"move_unselected_to_deck_bottom","from":"seen","selectedVariable":"chosen","order":"player_choice","orderPrompt":"남은 카드의 덱 아래 순서를 정하세요."}],"oncePerTurn":true,"reviewNotes":{"sourceText":"【解決編】【宣言】【ターン1】〚裏向きの証拠2つを表向きにする〛：自分のデッキの上から3枚を見る。その中から《服部平次》または《遠山和葉》を1枚まで公開して手札に加え、残りを好きな順番でデッキの下に置く。この能力は自分の現場に《服部平次》または《遠山和葉》がいる場合に宣言できる。"}},{"effectId":"card-0531-activated-once-ready-or-charge-green-level8","cardIds":["0531"],"cardNameJa":"服部平次＆遠山和葉","cardNameKo":"핫토리 헤이지&토야마 카즈하","trigger":{"event":"character.activated_ability","timing":"after"},"allowPartnerArea":true,"oncePerTurn":true,"activationLabelKo":"레벨 8 이하 녹 캐릭터 액티브화 또는 돌격 부여","conditions":[{"fact":"player.partner.color","value":"green","operator":"equals"}],"steps":[{"op":"offer_reaction","actor":"controller","saveAs":"mode","reactionId":"card-0531-choose-ready-or-charge","prompt":"레벨 8 이하의 녹 캐릭터를 액티브로 만들까요, 아니면 턴 종료 시까지 돌격을 부여할까요?","choices":["액티브화","돌격 부여"]},{"op":"select_cards","from":"both_fields","min":0,"max":1,"saveAs":"ready_target","optional":true,"when":{"fact":"vars.mode","value":"액티브화","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"green","operator":"equals"},{"field":"level","value":8,"operator":"less_than_or_equal"}]},"prompt":"액티브로 만들 레벨 8 이하의 녹 캐릭터를 최대 1장 선택하세요."},{"op":"ready_cards","target":"vars.ready_target","when":{"fact":"vars.mode","value":"액티브화","operator":"equals"}},{"op":"select_cards","from":"both_fields","min":0,"max":1,"saveAs":"charge_target","optional":true,"when":{"fact":"vars.mode","value":"돌격 부여","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"color","value":"green","operator":"equals"},{"field":"level","value":8,"operator":"less_than_or_equal"}]},"prompt":"턴 종료 시까지 돌격을 부여할 레벨 8 이하의 녹 캐릭터를 최대 1장 선택하세요."},{"op":"grant_keyword","target":"vars.charge_target","keyword":"charge","duration":"turn_end","displayNameKo":"돌격","when":{"fact":"vars.mode","value":"돌격 부여","operator":"equals"}}],"reviewNotes":{"sourceText":"【パートナー緑】【宣言】【ターン1】レベル8以下の【緑】のキャラを1枚まで選び、アクティブにするか、ターン終了時まで〚突撃〛を与える。","interpretation":"녹 파트너 조건의 턴당 1회 선언 능력입니다. 액티브화와 턴 종료까지 돌격 부여 중 하나를 선택합니다. 스턴 상태 캐릭터를 액티브화할 경우 규칙에 따라 슬립 상태가 되고 스턴은 유지됩니다."}},{"effectId":"card-0531-when-heiji-or-self-enters-rest-character","cardIds":["0531"],"cardNameJa":"服部平次＆遠山和葉","cardNameKo":"핫토리 헤이지&토야마 카즈하","trigger":{"event":"character.entered_field","timing":"after","scope":"field_watch"},"allowPartnerArea":true,"oncePerTurn":true,"conditions":[{"allOf":[{"fact":"entry.controller_is_source_controller","value":true,"operator":"equals"},{"anyOf":[{"fact":"entry.source.card_id","value":"0531","operator":"equals"},{"fact":"entry.source.card_name","value":"服部平次","operator":"name_matches"}]}]}],"steps":[{"op":"select_cards","from":"both_fields","min":0,"max":1,"saveAs":"rest_target","optional":true,"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"is_active","operator":"equals","value":true}]},"prompt":"핫토리 헤이지 또는 헤이지&카즈하가 등장했습니다. 슬립시킬 캐릭터를 최대 1장 선택하세요."},{"op":"rest_cards","target":"vars.rest_target"}],"reviewNotes":{"sourceText":"【ターン1】自分の現場に〚カード名［服部平次］〛か〚［遠山和葉］〛が登場したとき、キャラを1枚まで選び、スリープさせる。この能力はパートナーエリアでも発動する。","interpretation":"턴당 1회. 자신의 현장에 핫토리 헤이지 또는 이 카드 자신(헤이지&카즈하)이 등장했을 때 캐릭터 1장까지 슬립시킵니다. 파트너 에이리어에서도 발동합니다."}},{"effectId":"card-0419-when-heiji-or-self-enters-disable-opponent-ability","cardIds":["0419"],"cardNameJa":"遠山和葉","cardNameKo":"토야마 카즈하","trigger":{"event":"character.entered_field","timing":"after","scope":"field_watch"},"conditions":[{"allOf":[{"fact":"entry.controller_is_source_controller","value":true,"operator":"equals"},{"anyOf":[{"fact":"entry.source.card_name","value":"服部平次","operator":"name_matches"},{"fact":"entry.source.card_name","value":"遠山和葉","operator":"name_matches"}]}]}],"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"saveAs":"silence_target","optional":true,"filter":{"field":"card_type","value":"character","operator":"equals"},"targetController":"opponent","prompt":"토야마 카즈하 또는 핫토리 헤이지가 등장했습니다. 원래 능력을 턴 종료 시까지 무효화할 상대 캐릭터를 최대 1장 선택하세요."},{"op":"disable_original_abilities","target":"vars.silence_target"}],"reviewNotes":{"sourceText":"このキャラか〚カード名［服部平次］〛が自分の現場に登場したとき、相手の現場にいるキャラを1枚まで選び、ターン終了時まで元の能力を無効にする。","interpretation":"이 토야마 카즈하 또는 핫토리 헤이지가 자신의 현장에 등장하면 상대 현장의 캐릭터 1장까지 선택합니다. 선택한 캐릭터의 원래 능력만 턴 종료 시까지 무효화하며, 다른 카드가 부여한 능력과 이미 해결된 효과는 유지합니다. 변장으로 교체된 캐릭터에도 무효화 상태를 이어받습니다."}},{"effectId":"card-0419-opponent-turn-field-remove-draw","cardIds":["0419"],"cardNameJa":"遠山和葉","cardNameKo":"토야마 카즈하","trigger":{"event":"character.removed_from_field","timing":"after","scope":"source"},"conditions":[{"fact":"turn.is_opponent_turn","value":true,"operator":"equals"}],"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"reviewNotes":{"sourceText":"【相手ターン中】【現場リムーブ時】カードを1枚引く。","interpretation":"상대 턴 중 이 카드가 현장에서 리무브 에이리어로 이동했을 때 카드 1장을 뽑습니다. 효과에 의한 리무브도 포함합니다."}},{"effectId":"card-0419-solution-declare-discard-hand-sleep-revive-heiji-level5","cardIds":["0419"],"cardNameJa":"遠山和葉","cardNameKo":"토야마 카즈하","trigger":{"event":"character.activated_ability","timing":"after"},"activationLabelKo":"패 1장 리무브·슬립으로 리무브 에이리어의 레벨 5 이하 헤이지 등장","conditions":[{"fact":"player.partner.color","value":"green","operator":"equals"},{"fact":"player.case_phase","value":"solution","operator":"equals"}],"steps":[{"op":"select_cards","from":"hand","min":1,"max":1,"saveAs":"hand_cost","optional":false,"prompt":"토야마 카즈하의 선언 비용으로 패 1장을 선택해 리무브하세요."},{"op":"move_cards","to":"remove_area","from":"vars.hand_cost"},{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","from":"remove_area","min":0,"max":1,"saveAs":"heiji_to_deploy","optional":true,"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"card_name","value":"服部平次","operator":"name_matches"},{"field":"level","value":5,"operator":"less_than_or_equal"}]},"prompt":"리무브 에이리어에서 레벨 5 이하의 핫토리 헤이지를 최대 1장 선택해 등장시킬 수 있습니다."},{"op":"calculate_switch_count","deploymentVariable":"vars.heiji_to_deploy","saveAs":"switch_count","when":{"fact":"vars.heiji_to_deploy.count","value":0,"operator":"greater_than"}},{"op":"select_cards","from":"field","minFrom":"vars.switch_count","maxFrom":"vars.switch_count","saveAs":"switch_targets","optional":true,"targetController":"self","when":{"fact":"vars.switch_count","value":0,"operator":"greater_than"},"filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"현장에 캐릭터가 5장 있어 등장 공간이 부족합니다. 리무브할 자신의 현장 캐릭터를 선택하세요."},{"op":"move_cards","to":"remove_area","from":"vars.switch_targets","when":{"fact":"vars.switch_count","value":0,"operator":"greater_than"}},{"op":"move_cards","to":"field","from":"vars.heiji_to_deploy","entryMethod":"event_effect","when":{"fact":"vars.heiji_to_deploy.count","value":0,"operator":"greater_than"}}],"reviewNotes":{"sourceText":"【パートナー緑】【解決編】【宣言】【スリープ】〚手札を1枚リムーブする〛：自分のリムーブエリアにあるレベル5以下の〚カード名［服部平次］〛を1枚まで選び、登場させる。","interpretation":"녹 파트너·해결편에서 사용합니다. 이 캐릭터를 슬립시키고 패 1장을 리무브한 뒤, 리무브 에이리어의 레벨 5 이하 핫토리 헤이지를 최대 1장 등장시킵니다. 현장 캐릭터가 이미 5장이라면 규칙에 따라 1장을 스위치합니다."}},{"effectId":"card-0971-activated-face-down-set-or-hand-cost-stun-rested-character","cardIds":["0971"],"cardNameJa":"大岡紅葉","cardNameKo":"오오카 모미지","trigger":{"event":"character.activated_ability","timing":"after"},"oncePerTurn":true,"activationLabelKo":"세트 카드 또는 패 1장 리무브로 슬립 캐릭터 스턴","steps":[{"op":"select_cards","from":"hand_or_attachment","min":1,"max":1,"saveAs":"stun_cost","optional":false,"filter":{"field":"face_up","value":false,"operator":"equals"},"prompt":"현장 캐릭터에게 뒷면으로 세트된 카드 1장 또는 패 1장을 선택해 리무브하세요."},{"op":"move_cards","to":"remove_area","from":"vars.stun_cost"},{"op":"select_cards","from":"both_fields","min":0,"max":1,"saveAs":"stun_target","optional":true,"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"status","value":"rested","operator":"equals"}]},"prompt":"슬립 상태인 캐릭터를 최대 1장 선택해 스턴 상태로 만드세요."},{"op":"stun_cards","target":"vars.stun_target"}],"reviewNotes":{"sourceText":"【宣言】【ターン1】〚現場にいるキャラに裏向きでセットされているカード1枚か、手札を1枚リムーブする〛：スリープ状態のキャラを1枚まで選び、スタンさせる。","interpretation":"턴당 1회. 자신의 현장 캐릭터에 뒷면으로 세트된 카드 1장 또는 패 1장을 비용으로 리무브합니다. 그 후 슬립 캐릭터 1장까지 스턴시킵니다. 스턴 캐릭터를 액티브로 만들려 하면 슬립 처리되며 스턴은 유지됩니다."}},{"effectId":"card-1083-partner-green-sleep-remove-level8-character","cardIds":["1083"],"cardNameJa":"遠山和葉","cardNameKo":"토야마 카즈하","trigger":{"event":"character.activated_ability","timing":"after"},"activationLabelKo":"슬립으로 레벨 8 이하 캐릭터 리무브","conditions":[{"fact":"player.partner.color","value":"green","operator":"equals"}],"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","from":"both_fields","min":0,"max":1,"saveAs":"level8_target","optional":true,"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":8,"operator":"less_than_or_equal"}]},"prompt":"레벨 8 이하의 캐릭터를 최대 1장 선택해 리무브하세요."},{"op":"move_cards","to":"remove_area","from":"vars.level8_target"}],"reviewNotes":{"sourceText":"【パートナー緑】【宣言】【スリープ】：レベル8以下のキャラを1枚まで選び、リムーブする。","interpretation":"녹 파트너 조건의 선언 능력입니다. 이 캐릭터를 슬립시키고, 레벨 8 이하 캐릭터 1장까지 선택해 리무브합니다."}},{"effectId":"card-1083-activated-remove-two-facedown-heiji-green-police-set-cards","cardIds":["1083"],"cardNameJa":"遠山和葉","cardNameKo":"토야마 카즈하","trigger":{"event":"character.activated_ability","timing":"after"},"oncePerTurn":true,"activationLabelKo":"헤이지·녹색 경찰 캐릭터의 뒷면 세트 카드 2장 리무브","conditions":[{"fact":"player.partner.color","value":"green","operator":"equals"}],"steps":[{"op":"select_cards","from":"heiji_green_police_attachments","min":2,"max":2,"saveAs":"set_cost","optional":false,"filter":{"field":"face_up","value":false,"operator":"equals"},"prompt":"자신의 현장에서 핫토리 헤이지 또는 녹색·경찰 특징 캐릭터에 뒷면으로 세트된 카드 2장을 선택해 리무브하세요. 두 캐릭터에 1장씩 나누어 선택해도 됩니다."},{"op":"move_cards","to":"remove_area","from":"vars.set_cost"},{"op":"select_cards","from":"both_fields","min":0,"max":1,"saveAs":"level7_rest_target","optional":true,"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"less_than_or_equal"},{"field":"status","value":"rested","operator":"equals"}]},"prompt":"레벨 7 이하의 슬립 상태인 캐릭터를 최대 1장 선택해 리무브하세요."},{"op":"move_cards","to":"remove_area","from":"vars.level7_rest_target"}],"reviewNotes":{"sourceText":"【宣言】【ターン1】〚現場にいるカード名［服部平次］か【緑】の特徴［警察］のキャラに裏向きでセットされているカードを合わせて2枚リムーブする〛：レベル7以下のスリープ状態のキャラを1枚まで選び、リムーブする。","interpretation":"턴당 1회. 자신의 현장에 있는 핫토리 헤이지 또는 녹색·경찰 특징 캐릭터에 뒷면으로 세트된 카드 2장을 리무브합니다. 두 장은 한 캐릭터에 모두 세트되어 있어도 되고, 두 캐릭터에 나누어 세트되어 있어도 됩니다. 이후 레벨 7 이하의 슬립 캐릭터 1장까지 리무브합니다."}},{"effectId":"card-0794-activated-discard-hand-remove-character","cardIds":["0794"],"cardNameKo":"세라 마스미&메리","cardNameJa":"世良真純＆メアリー","trigger":{"event":"character.activated_ability","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.partner.color","operator":"equals","value":"red"},{"fact":"player.hand.count","operator":"greater_than_or_equal","value":1}],"steps":[{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","prompt":"비용으로 자신의 손패 1장을 선택해 리무브하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area"},{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"field":"card_type","operator":"equals","value":"character"},"prompt":"리무브할 상대 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"target","to":"remove_area","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"oncePerTurn":true,"allowRestedSource":true,"activationLabelKo":"손패 1장 리무브 후 캐릭터 리무브"},{"effectId":"card-0794-activated-draw-at-hand-two","cardIds":["0794"],"cardNameKo":"세라 마스미&메리","cardNameJa":"世良真純＆メアリー","trigger":{"event":"character.activated_ability","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.hand.count","operator":"less_than_or_equal","value":2}],"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"oncePerTurn":true,"allowPartnerArea":true,"allowRestedSource":true,"activationLabelKo":"손패 2장 이하일 때 1장 드로우"},{"effectId":"card-0220-partner-red-end-turn-remove-ap8000","cardIds":["0220"],"cardNameKo":"오키야 스바루","cardNameJa":"沖矢昴","trigger":{"event":"player.turn_ended","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.partner.color","operator":"equals","value":"red"},{"fact":"source.status","operator":"in","value":["rested","stunned"]}],"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"less_than_or_equal","value":8000}]},"prompt":"AP 8000 이하인 상대 캐릭터를 최대 1장 선택해 리무브하세요."},{"op":"move_cards","from":"target","to":"remove_area","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"scope":"field_watch"},{"effectId":"card-0220-activated-grant-bullet-or-charge-case","cardIds":["0220"],"cardNameKo":"오키야 스바루","cardNameJa":"沖矢昴","trigger":{"event":"character.activated_ability","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true}],"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","from":"field","targetController":"self","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"color","operator":"equals","value":"red"},{"field":"level","operator":"less_than_or_equal","value":7}]},"prompt":"자신의 현장에서 레벨 7 이하 적 캐릭터를 최대 1장 선택하세요."},{"op":"offer_reaction","reactionId":"card-0220-keyword-choice","actor":"controller","choices":["bullet","charge_case"],"saveAs":"keyword_choice","when":{"fact":"vars.target.count","operator":"greater_than","value":0},"prompt":"선택한 캐릭터에 부여할 키워드를 선택하세요."},{"op":"grant_keyword","target":"vars.target","keyword":"bullet","duration":"turn_end","displayNameKo":"브렛","when":{"fact":"vars.keyword_choice","operator":"equals","value":"bullet"}},{"op":"grant_keyword","target":"vars.target","keyword":"charge_case","duration":"turn_end","displayNameKo":"돌격 [사건]","when":{"fact":"vars.keyword_choice","operator":"equals","value":"charge_case"}}],"oncePerTurn":true,"activationLabelKo":"브렛 또는 돌격 [사건] 부여"},{"effectId":"card-0798-activated-remove-level8-hand-two","cardIds":["0798"],"cardNameKo":"혼도 히데미","cardNameJa":"本堂瑛海","trigger":{"event":"character.activated_ability","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.partner.color","operator":"equals","value":"red"},{"fact":"player.hand.count","operator":"less_than_or_equal","value":2}],"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"level","operator":"less_than_or_equal","value":8}]},"prompt":"리무브할 상대 레벨 8 이하 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"target","to":"remove_area","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"oncePerTurn":true,"allowRestedSource":true,"activationLabelKo":"손패 2장 이하일 때 레벨 8 이하 리무브"},{"effectId":"card-0798-activated-revive-red-from-remove-file8","cardIds":["0798"],"cardNameKo":"혼도 히데미","cardNameJa":"本堂瑛海","trigger":{"event":"character.activated_ability","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.partner.color","operator":"equals","value":"red"},{"fact":"player.file.count","operator":"greater_than_or_equal","value":8},{"fact":"player.hand.count","operator":"greater_than_or_equal","value":1}],"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","prompt":"비용으로 손패 1장을 선택해 리무브하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area"},{"op":"move_top_file_cards","count":1,"to":"remove_area"},{"op":"select_cards","from":"remove_area","min":0,"max":1,"optional":true,"saveAs":"deployment","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"color","operator":"equals","value":"red"},{"field":"level","operator":"less_than_or_equal","value":7}]},"prompt":"리무브 에이리어에서 레벨 7 이하 적 캐릭터를 최대 1장 선택해 등장시키세요."},{"op":"move_cards","from":"deployment","to":"field","when":{"fact":"vars.deployment.count","operator":"greater_than","value":0},"entryMethod":"character_ability"}],"oncePerTurn":true,"activationLabelKo":"파일 1장과 손패 1장을 리무브해 적 캐릭터 재등장","reviewNotes":{"interpretation":"FILE8 비용으로 혼도 히데미 본인을 슬립시키고, 손패 1장과 FILE 맨 위 카드 1장을 리무브한 뒤 리무브 에이리어의 레벨 7 이하 적 캐릭터를 최대 1장 액티브 상태로 등장시킵니다. 이 효과는 혼도 히데미를 다시 액티브로 만들거나 등장 캐릭터를 슬립시키지 않습니다."}},{"effectId":"card-0797-on-enter-revive-red-level5","cardIds":["0797"],"cardNameKo":"하네다 슈키치","cardNameJa":"羽田秀𠮷","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[{"fact":"player.partner.color","operator":"equals","value":"red"}],"steps":[{"op":"filter_cards","from":"remove_area","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"color","operator":"equals","value":"red"},{"field":"level","operator":"less_than_or_equal","value":5}]},"saveAs":"available_deployments"},{"op":"offer_reaction","reactionId":"card-0797-revive-red-level5","actor":"controller","choices":["yes","no"],"saveAs":"revive_choice","when":{"allOf":[{"fact":"vars.available_deployments.count","operator":"greater_than","value":0},{"fact":"player.hand.count","operator":"greater_than_or_equal","value":1}]},"prompt":"하네다 슈키치를 슬립시키고 손패 1장을 리무브해 적 레벨 5 이하 캐릭터를 재등장시킬까요?"},{"op":"pay_cost","cost":"sleep_source_character","when":{"fact":"vars.revive_choice","operator":"equals","value":"yes"}},{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","when":{"fact":"vars.revive_choice","operator":"equals","value":"yes"},"prompt":"비용으로 손패 1장을 선택해 리무브하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.revive_choice","operator":"equals","value":"yes"}},{"op":"select_cards","from":"field","targetController":"self","min":1,"max":1,"optional":false,"saveAs":"field_slot_cost","filter":{"field":"card_type","operator":"equals","value":"character"},"prompt":"현장이 캐릭터 5장으로 가득 찼습니다. 재등장 자리를 만들기 위해 자신의 현장 캐릭터 1장을 리무브하세요.","when":{"allOf":[{"fact":"vars.revive_choice","operator":"equals","value":"yes"},{"fact":"player.field.character.count","operator":"greater_than_or_equal","value":5}]}},{"op":"move_cards","from":"field_slot_cost","to":"remove_area","when":{"allOf":[{"fact":"vars.revive_choice","operator":"equals","value":"yes"},{"fact":"vars.field_slot_cost.count","operator":"greater_than","value":0}]}},{"op":"select_cards","from":"remove_area","min":0,"max":1,"optional":true,"saveAs":"deployment","when":{"fact":"vars.revive_choice","operator":"equals","value":"yes"},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"color","operator":"equals","value":"red"},{"field":"level","operator":"less_than_or_equal","value":5}]},"prompt":"리무브 에이리어에서 레벨 5 이하 적 캐릭터를 최대 1장 선택해 등장시키세요."},{"op":"move_cards","from":"deployment","to":"field","entryMethod":"character_ability","when":{"allOf":[{"fact":"vars.revive_choice","operator":"equals","value":"yes"},{"fact":"vars.deployment.count","operator":"greater_than","value":0}]}},{"op":"rest_cards","target":"vars.deployment","when":{"allOf":[{"fact":"vars.revive_choice","operator":"equals","value":"yes"},{"fact":"vars.deployment.count","operator":"greater_than","value":0}]}},{"op":"ready_source_character","when":{"allOf":[{"fact":"vars.revive_choice","operator":"equals","value":"yes"},{"fact":"vars.deployment.count","operator":"greater_than","value":0},{"fact":"player.hand.count","operator":"less_than_or_equal","value":2}]}},{"op":"ready_cards","target":"vars.deployment","when":{"allOf":[{"fact":"vars.revive_choice","operator":"equals","value":"yes"},{"fact":"vars.deployment.count","operator":"greater_than","value":0},{"fact":"player.hand.count","operator":"less_than_or_equal","value":2}]}}],"activationLabelKo":"손패 1장 리무브 후 적 캐릭터 재등장"},{"effectId":"card-0797-hirameki-draw","cardIds":["0797"],"cardNameKo":"하네다 슈키치","cardNameJa":"羽田秀𠮷","trigger":{"event":"evidence.card_removed","timing":"after"},"conditions":[],"steps":[{"op":"draw_cards","count":1,"destination":"hand"}]},{"effectId":"card-0885-end-turn-draw-until-two","cardIds":["0885"],"cardNameKo":"오키야 스바루","cardNameJa":"沖矢昴","trigger":{"event":"player.turn_ended","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true}],"steps":[{"op":"calculate_hand_difference","mode":"deficit","targetCount":2,"saveAs":"draw_count"},{"op":"draw_cards","countFrom":"vars.draw_count","destination":"hand"}],"scope":"field_watch"},{"effectId":"card-0885-activated-discard-until-two-remove-character","cardIds":["0885"],"cardNameKo":"오키야 스바루","cardNameJa":"沖矢昴","trigger":{"event":"character.activated_ability","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.partner.color","operator":"equals","value":"red"}],"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"calculate_hand_difference","mode":"excess","targetCount":2,"saveAs":"discard_count"},{"op":"select_cards","from":"hand","minFrom":"vars.discard_count","maxFrom":"vars.discard_count","min":0,"max":0,"optional":true,"saveAs":"hand_cost","prompt":"손패가 2장이 될 때까지 리무브할 카드를 선택하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.hand_cost.count","operator":"greater_than","value":0}},{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"field":"card_type","operator":"equals","value":"character"},"prompt":"리무브할 상대 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"target","to":"remove_area","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"activationLabelKo":"손패를 2장으로 맞추고 캐릭터 리무브"},{"effectId":"card-0134-continuous-red-partner-swift","cardIds":["0134"],"cardNameKo":"아카이 슈이치","cardNameJa":"赤井秀一","trigger":{"event":"continuous.recalculate","timing":"continuous"},"conditions":[{"fact":"player.partner.color","operator":"equals","value":"red"}],"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"swift","duration":"while_condition_true","modifierId":"red-handless-partner-swift","displayNameKo":"신속"}],"continuous":true},{"effectId":"card-0696-on-enter-solution-return-level5","cardIds":["0696"],"cardNameKo":"제임스 블랙","cardNameJa":"ジェイムズ・ブラック","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[{"fact":"player.case_phase","operator":"equals","value":"solution"}],"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"level","operator":"less_than_or_equal","value":5}]},"prompt":"상대 현장에서 레벨 5 이하 캐릭터를 최대 1장 선택해 상대 손패로 돌리세요."},{"op":"move_cards","from":"target","to":"hand","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"activationLabelKo":"해결편 등장 시 레벨 5 이하 상대 캐릭터 패로 이동"},{"effectId":"card-0696-activated-opponent-discards-hand","cardIds":["0696"],"cardNameKo":"제임스 블랙","cardNameJa":"ジェイムズ・ブラック","trigger":{"event":"character.activated_ability","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"opponent.hand.count","operator":"greater_than_or_equal","value":4}],"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","from":"opponent_hand","chooser":"opponent","min":1,"max":1,"optional":false,"saveAs":"opponent_hand_cost","prompt":"상대가 자신의 손패 1장을 선택해 리무브합니다."},{"op":"move_cards","from":"opponent_hand_cost","to":"remove_area"}],"activationLabelKo":"상대 손패 4장 이상일 때 손패 1장 리무브"},{"effectId":"card-0696-hirameki-draw","cardIds":["0696"],"cardNameKo":"제임스 블랙","cardNameJa":"ジェイムズ・ブラック","trigger":{"event":"evidence.card_removed","timing":"after"},"conditions":[],"steps":[{"op":"draw_cards","count":1,"destination":"hand"}]},{"effectId":"card-0224-on-enter-give-evidence-grant-charge-case","cardIds":["0224"],"cardNameKo":"세라 마스미","cardNameJa":"世良真純","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[],"steps":[{"op":"offer_reaction","reactionId":"card-0224-offer-opponent-evidence-and-charge-case","actor":"controller","choices":["yes","no"],"saveAs":"give_evidence","prompt":"상대에게 증거 1개를 주고, 다른 적 캐릭터 1장까지 돌격 [사건]을 부여할까요?"},{"op":"gain_evidence","count":1,"targetOwner":"opponent","when":{"fact":"vars.give_evidence","operator":"equals","value":"yes"}},{"op":"select_cards","from":"field","targetController":"self","excludeSource":true,"min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"color","operator":"equals","value":"red"}]},"prompt":"이 캐릭터 이외의 자신의 적 캐릭터를 최대 1장 선택해 돌격 [사건]을 부여하세요.","when":{"fact":"vars.give_evidence","operator":"equals","value":"yes"}},{"op":"grant_keyword","target":"vars.target","keyword":"charge_case","duration":"turn_end","displayNameKo":"돌격 [사건]","when":{"allOf":[{"fact":"vars.give_evidence","operator":"equals","value":"yes"},{"fact":"vars.target.count","operator":"greater_than","value":0}]}}]},{"effectId":"card-0224-hirameki-draw","cardIds":["0224"],"cardNameKo":"세라 마스미","cardNameJa":"世良真純","trigger":{"event":"evidence.card_removed","timing":"after"},"conditions":[],"steps":[{"op":"draw_cards","count":1,"destination":"hand"}]},{"effectId":"card-0799-on-enter-hand-two-red-level7-charge","cardIds":["0799"],"cardNameKo":"아라이데 토모아키","cardNameJa":"新出智明","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[{"fact":"player.hand.count","operator":"less_than_or_equal","value":2}],"steps":[{"op":"select_cards","from":"field","targetController":"self","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"color","operator":"equals","value":"red"},{"field":"level","operator":"greater_than_or_equal","value":7}]},"prompt":"자신의 레벨 7 이상 적 캐릭터를 최대 1장 선택해 AP+1000과 돌격을 부여하세요."},{"op":"modify_stat","target":"vars.target","stat":"ap","amount":1000,"duration":"turn_end","stacking":"additive","when":{"fact":"vars.target.count","operator":"greater_than","value":0}},{"op":"grant_keyword","target":"vars.target","keyword":"charge","duration":"turn_end","displayNameKo":"돌격","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"activationLabelKo":"손패 2장 이하일 때 레벨 7 이상 적 캐릭터 강화"},{"effectId":"card-0143-continuous-red-partner-charge","cardIds":["0143"],"cardNameKo":"안드레 캐멀","cardNameJa":"アンドレ・キャメル","trigger":{"event":"continuous.recalculate","timing":"continuous"},"conditions":[{"fact":"player.partner.color","operator":"equals","value":"red"}],"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","duration":"while_condition_true","modifierId":"red-handless-partner-charge","displayNameKo":"돌격"}],"continuous":true},{"effectId":"card-0802-on-enter-mislead-and-search-red","cardIds":["0802"],"cardNameKo":"제임스 블랙","cardNameJa":"ジェイムズ・ブラック","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[],"steps":[{"op":"set_mislead_value","target":"source_character","value":1,"duration":"while_in_field"},{"op":"offer_reaction","reactionId":"card-0802-discard-search-red","actor":"controller","choices":["yes","no"],"saveAs":"search_choice","when":{"fact":"player.hand.count","operator":"greater_than_or_equal","value":1},"prompt":"손패 1장을 리무브하고 덱 위 4장에서 적 카드를 찾아볼까요?"},{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","when":{"fact":"vars.search_choice","operator":"equals","value":"yes"},"prompt":"비용으로 손패 1장을 선택해 리무브하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.search_choice","operator":"equals","value":"yes"}},{"op":"peek_top_cards","count":4,"allowFewer":true,"saveAs":"seen","when":{"fact":"vars.search_choice","operator":"equals","value":"yes"}},{"op":"select_cards","from":"seen","min":0,"max":1,"optional":true,"saveAs":"selected_red","filter":{"field":"color","operator":"equals","value":"red"},"prompt":"공개해 손패에 추가할 적 카드를 최대 1장 선택하세요.","when":{"fact":"vars.search_choice","operator":"equals","value":"yes"}},{"op":"reveal_cards","from":"selected_red","to":["opponent"],"awaitAcknowledgement":true,"when":{"allOf":[{"fact":"vars.search_choice","operator":"equals","value":"yes"},{"fact":"vars.selected_red.count","operator":"greater_than","value":0}]}},{"op":"move_cards","from":"selected_red","to":"hand","when":{"allOf":[{"fact":"vars.search_choice","operator":"equals","value":"yes"},{"fact":"vars.selected_red.count","operator":"greater_than","value":0}]}},{"op":"move_unselected_to_deck_bottom","from":"seen","selectedVariable":"selected_red","order":"player_choice","when":{"fact":"vars.search_choice","operator":"equals","value":"yes"}},{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"second_hand_cost","prompt":"적 카드를 손패에 추가했다면 손패 1장을 추가로 리무브하세요.","when":{"allOf":[{"fact":"vars.search_choice","operator":"equals","value":"yes"},{"fact":"vars.selected_red.count","operator":"greater_than","value":0}]}},{"op":"move_cards","from":"second_hand_cost","to":"remove_area","when":{"allOf":[{"fact":"vars.search_choice","operator":"equals","value":"yes"},{"fact":"vars.selected_red.count","operator":"greater_than","value":0}]}}]},{"effectId":"card-1120-case-solution-discard-hand","cardIds":["1120"],"cardNameKo":"골동품 쟁반은 숨길 수 없다","cardNameJa":"骨董盆は隠せない","trigger":{"event":"case.solution_entered","timing":"after"},"conditions":[{"fact":"player.hand.count","operator":"greater_than_or_equal","value":1}],"steps":[{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","when":{"fact":"player.hand.count","operator":"greater_than_or_equal","value":1},"prompt":"사건이 해결편이 되었으므로 손패 1장을 리무브하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area"}]},{"effectId":"card-1120-antique-tray-case-effect","cardIds":["1120"],"cardNameKo":"골동품 쟁반은 숨길 수 없다","cardNameJa":"骨董盆は隠せない","trigger":{"event":"case.activated_ability","timing":"after"},"conditions":[{"fact":"player.case_phase","operator":"equals","value":"solution"}],"steps":[{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","prompt":"비용으로 손패 1장을 선택해 리무브하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area"},{"op":"peek_top_cards","count":2,"allowFewer":true,"saveAs":"top_two"},{"op":"move_cards","from":"top_two","to":"remove_area"},{"op":"offer_reaction","reactionId":"card-1120-antique-tray-mode","actor":"controller","choices":["ap","draw"],"saveAs":"mode","when":{"fact":"player.hand.count","operator":"less_than_or_equal","value":2},"prompt":"사건 효과: 캐릭터 AP+2000 또는 손패 2장 이하일 때 1장 드로우 중 하나를 선택하세요."},{"op":"offer_reaction","reactionId":"card-1120-antique-tray-mode","actor":"controller","choices":["ap"],"saveAs":"mode","when":{"fact":"player.hand.count","operator":"greater_than","value":2},"prompt":"사건 효과: 캐릭터 AP+2000을 선택하세요."},{"op":"select_cards","from":"both_fields","targetController":"any","min":0,"max":1,"optional":true,"saveAs":"ap_target","filter":{"field":"card_type","operator":"equals","value":"character"},"when":{"fact":"vars.mode","operator":"equals","value":"ap"},"prompt":"턴 종료 시까지 AP를 +2000할 캐릭터를 최대 1장 선택하세요."},{"op":"modify_stat","target":"vars.ap_target","stat":"ap","amount":2000,"duration":"turn_end","stacking":"additive","when":{"allOf":[{"fact":"vars.mode","operator":"equals","value":"ap"},{"fact":"vars.ap_target.count","operator":"greater_than","value":0}]}},{"op":"draw_cards","count":1,"destination":"hand","when":{"fact":"vars.mode","operator":"equals","value":"draw"}}],"oncePerTurn":true,"activationLabelKo":"손패와 덱 위 카드 2장 리무브 후 모드 선택"},{"effectId":"card-1121-field-watch-remove-level9-on-police-academy-enter","cardIds":["1121"],"cardNameJa":"松田陣平＆萩原研二","cardNameKo":"마츠다 진페이＆하기와라 켄지","trigger":{"event":"character.entered_field","scope":"field_watch","timing":"after"},"oncePerTurn":true,"conditions":[{"fact":"player.partner.color","operator":"equals","value":"yellow"},{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"entry.controller_is_source_controller","operator":"equals","value":true},{"anyOf":[{"fact":"entry.source.card_name","operator":"name_matches","value":"降谷零"},{"fact":"entry.source.card_name","operator":"name_matches","value":"諸伏景光"},{"fact":"entry.source.card_name","operator":"name_matches","value":"伊達航"},{"fact":"entry.source.card_name","operator":"name_matches","value":"萩原研二"},{"fact":"entry.source.card_name","operator":"name_matches","value":"松田陣平"}]},{"fact":"source.instance_id","operator":"not_equals","value":{"fact":"entry.source.instance_id"}}],"steps":[{"op":"select_cards","from":"both_fields","min":0,"max":1,"optional":true,"saveAs":"target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"level","operator":"less_than_or_equal","value":9}]},"prompt":"리무브할 레벨 9 이하 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"target","to":"remove_area","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"reviewNotes":{"rationale":"파트너가 황이고 자신의 턴에 경찰학교 동기 5인 중 이 카드 이외의 캐릭터가 자신의 현장에 등장하면 턴당 1회, 양쪽 현장의 레벨 9 이하 캐릭터를 최대 1장 리무브한다.","sourceText":"【パートナー黄】【自分ターン中】【ターン1】自分の現場にこのキャラ以外のカード名［降谷零］か［諸伏景光］か［伊達航］か［萩原研二］か［松田陣平］が登場したとき、レベル9以下のキャラを1枚まで選び、リムーブする。"}},{"effectId":"card-1121-bond-furuya-end-turn-recover-police","cardIds":["1121"],"cardNameJa":"松田陣平＆萩原研二","cardNameKo":"마츠다 진페이＆하기와라 켄지","trigger":{"event":"player.turn_ended","timing":"after"},"conditions":[{"fact":"player.field.has_card_name","operator":"equals","value":"降谷零"},{"fact":"turn.is_source_controller_turn","operator":"equals","value":true}],"steps":[{"op":"select_cards","from":"hand","min":0,"max":1,"optional":true,"saveAs":"hand_cost","prompt":"손패 1장을 리무브하면 레벨 3 이하 경찰 캐릭터를 등장시킬 수 있습니다."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.hand_cost.count","operator":"greater_than","value":0}},{"op":"select_cards","from":"remove_area","min":0,"max":1,"optional":true,"saveAs":"recovered","when":{"fact":"vars.hand_cost.count","operator":"greater_than","value":0},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"level","operator":"less_than_or_equal","value":3},{"field":"trait","operator":"has_trait","value":"警察"}]},"prompt":"등장시킬 레벨 3 이하 경찰 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"recovered","to":"field","when":{"fact":"vars.recovered.count","operator":"greater_than","value":0},"entryMethod":"character_ability","rested":true}],"reviewNotes":{"rationale":"인연 [후루야 레이]가 성립한 상태에서 자신의 턴 종료 시 손패 1장을 임의로 리무브할 수 있으며, 지불한 경우 리무브 에이리어의 레벨 3 이하 경찰 캐릭터를 최대 1장 슬립 상태로 등장시킨다.","sourceText":"【絆［降谷零］】自分のターン終了時、手札を1枚リムーブしてもよい。そうした場合、自分のリムーブエリアにあるレベル3以下の特徴［警察］のキャラを1枚まで選び、スリープ状態で登場させる。"}},{"effectId":"card-1121-activated-bond-target-ap-plus-2000","cardIds":["1121"],"cardNameJa":"松田陣平＆萩原研二","cardNameKo":"마츠다 진페이＆하기와라 켄지","trigger":{"event":"character.activated_ability","timing":"immediate"},"oncePerTurn":true,"allowPartnerArea":true,"activationTiming":"turn","activationLabelKo":"선언 · 후루야 레이/모로후시 히로미츠/다테 와타루 AP +2000","conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true}],"steps":[{"op":"select_cards","from":"field","min":0,"max":1,"optional":true,"saveAs":"ap_target","filter":{"allOf":[{"field":"controller","operator":"equals","value":"self"},{"field":"card_type","operator":"equals","value":"character"},{"anyOf":[{"field":"card_name","operator":"name_matches","value":"降谷零"},{"field":"card_name","operator":"name_matches","value":"諸伏景光"},{"field":"card_name","operator":"name_matches","value":"伊達航"}]}]},"prompt":"턴 종료 시까지 AP를 2000 올릴 후루야 레이/모로후시 히로미츠/다테 와타루를 최대 1장 선택하세요."},{"op":"modify_stat","stat":"ap","target":"ap_target","amount":2000,"duration":"turn_end","stacking":"additive","when":{"fact":"vars.ap_target.count","operator":"greater_than","value":0}}],"reviewNotes":{"rationale":"턴당 1회 자신의 턴에 선언하여 후루야 레이, 모로후시 히로미츠 또는 다테 와타루 1장의 AP를 턴 종료까지 2000 올린다. 파트너 에이리어에서도 선언할 수 있다.","sourceText":"【宣言】【ターン1】自分の現場にいるカード名［降谷零］か［諸伏景光］か［伊達航］を1枚まで選び、ターン終了時までAP＋2000する。この能力はパートナーエリアでも宣言できる。"}},{"effectId":"card-1122-partner-yellow-charge","cardIds":["1122"],"cardNameJa":"伊達航","cardNameKo":"다테 와타루","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[{"fact":"player.partner.color","operator":"equals","value":"yellow"}],"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격"}],"reviewNotes":{"rationale":"파트너 색상이 황이면 등장한 턴부터 액션할 수 있도록 턴 종료까지 돌격을 부여한다.","sourceText":"【パートナー黄】このキャラは突撃を得る。"}},{"effectId":"card-1122-contact-removed-bond-followup-remove-level7","cardIds":["1122"],"cardNameJa":"伊達航","cardNameKo":"다테 와타루","trigger":{"event":"character.contact_removed_opponent","timing":"after"},"oncePerTurn":true,"conditions":[{"fact":"player.field.has_card_name","operator":"equals","value":"降谷零"}],"steps":[{"op":"select_cards","from":"hand","min":0,"max":1,"optional":true,"saveAs":"bond_cost","filter":{"anyOf":[{"field":"card_name","operator":"name_matches","value":"諸伏景光"},{"field":"card_name","operator":"name_matches","value":"萩原研二"},{"field":"card_name","operator":"name_matches","value":"松田陣平"}]},"prompt":"손패에서 모로후시 히로미츠/하기와라 켄지/마츠다 진페이 중 1장을 리무브할 수 있습니다."},{"op":"move_cards","from":"bond_cost","to":"remove_area","when":{"fact":"vars.bond_cost.count","operator":"greater_than","value":0}},{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"followup_target","when":{"fact":"vars.bond_cost.count","operator":"greater_than","value":0},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"level","operator":"less_than_or_equal","value":7}]},"prompt":"리무브할 레벨 7 이하 상대 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"followup_target","to":"remove_area","when":{"fact":"vars.followup_target.count","operator":"greater_than","value":0},"targetOwner":"opponent"}],"reviewNotes":{"rationale":"인연 [후루야 레이]가 성립한 상태에서 이 캐릭터와의 컨택으로 상대 캐릭터가 리무브되면 턴당 1회, 손패의 히로미츠/켄지/진페이 중 1장을 리무브하고 레벨 7 이하 상대 캐릭터를 추가로 최대 1장 리무브할 수 있다.","sourceText":"【絆［降谷零］】【ターン1】相手の現場にいるキャラがこのキャラとのコンタクトによってリムーブされたとき、手札からカード名［諸伏景光］か［萩原研二］か［松田陣平］を1枚リムーブしてもよい。そうした場合、レベル7以下のキャラを1枚まで選び、リムーブする。"}},{"effectId":"card-1123-continuous-charge","cardIds":["1123"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"continuous.recalculate","timing":"continuous"},"continuous":true,"conditions":[],"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge","duration":"while_condition_true","modifierId":"police-academy-1123-printed-charge"}],"reviewNotes":{"rationale":"카드에 상시 표기된 돌격 키워드를 필드에 있는 동안 적용한다.","sourceText":"突撃"}},{"effectId":"card-1123-bond-date-ready-at-turn-end","cardIds":["1123"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"player.turn_ended","timing":"after"},"conditions":[{"fact":"player.field.has_card_name","operator":"equals","value":"伊達航"}],"steps":[{"op":"ready_source_character"}],"reviewNotes":{"rationale":"인연 [다테 와타루]가 성립하면 자신의 턴 종료 시 후루야 레이를 액티브화한다.","sourceText":"【絆［伊達航］】自分のターン終了時、このキャラをアクティブにする。"}},{"effectId":"card-1123-bond-hagiwara-ap-plus-1000","cardIds":["1123"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"continuous.recalculate","timing":"continuous"},"continuous":true,"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.field.has_card_name","operator":"equals","value":"萩原研二"}],"steps":[{"op":"set_continuous_stat","stat":"ap","target":"source_character","amount":1000,"duration":"while_condition_true","modifierId":"police-academy-1123-bond-hagiwara-ap"}],"reviewNotes":{"rationale":"인연 [하기와라 켄지]가 성립한 자신의 턴 중 AP를 1000 올린다.","sourceText":"【絆［萩原研二］】【自分ターン中】AP＋1000。"}},{"effectId":"card-1123-bond-matsuda-ap-plus-1000","cardIds":["1123"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"continuous.recalculate","timing":"continuous"},"continuous":true,"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.field.has_card_name","operator":"equals","value":"松田陣平"}],"steps":[{"op":"set_continuous_stat","stat":"ap","target":"source_character","amount":1000,"duration":"while_condition_true","modifierId":"police-academy-1123-bond-matsuda-ap"}],"reviewNotes":{"rationale":"인연 [마츠다 진페이]가 성립한 자신의 턴 중 AP를 1000 올린다.","sourceText":"【絆［松田陣平］】【自分ターン中】AP＋1000。"}},{"effectId":"card-1129-solution-character-ability-entry-draw","cardIds":["1129"],"cardNameJa":"鬼塚八蔵","cardNameKo":"오니즈카 하치조","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[{"fact":"player.case_phase","operator":"equals","value":"solution"},{"fact":"entry.method","operator":"equals","value":"character_ability"}],"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"reviewNotes":{"rationale":"해결편 중 자신의 캐릭터 능력으로 등장한 경우 카드를 1장 드로우한다. 일반 수동 등장이나 이벤트 효과 등장에는 발동하지 않는다.","sourceText":"【解決編】【登場時】自分のキャラの能力によって登場した場合、カードを1枚引く。"}},{"effectId":"card-1129-hirameki-recover-police-academy-character","cardIds":["1129"],"cardNameJa":"鬼塚八蔵","cardNameKo":"오니즈카 하치조","trigger":{"event":"evidence.card_removed","timing":"after"},"steps":[{"op":"select_cards","from":"remove_area","min":0,"max":1,"optional":true,"saveAs":"recovered","filter":{"anyOf":[{"field":"card_name","operator":"name_matches","value":"降谷零"},{"field":"card_name","operator":"name_matches","value":"諸伏景光"},{"field":"card_name","operator":"name_matches","value":"伊達航"},{"field":"card_name","operator":"name_matches","value":"萩原研二"},{"field":"card_name","operator":"name_matches","value":"松田陣平"}]},"prompt":"패에 추가할 경찰학교 동기 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"recovered","to":"hand","when":{"fact":"vars.recovered.count","operator":"greater_than","value":0}}],"reviewNotes":{"rationale":"이 카드가 증거에서 리무브되면 리무브 에이리어의 경찰학교 동기 캐릭터 5종 중 1장까지 패로 회수한다.","sourceText":"【ヒラメキ】自分のリムーブエリアにあるカード名［降谷零］か［諸伏景光］か［伊達航］か［萩原研二］か［松田陣平］を1枚まで選び、手札に加える。"}},{"effectId":"card-1133-bond-matsuda-ap-plus-1000","cardIds":["1133"],"cardNameJa":"萩原研二","cardNameKo":"하기와라 켄지","trigger":{"event":"continuous.recalculate","timing":"continuous"},"continuous":true,"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.field.has_card_name","operator":"equals","value":"松田陣平"}],"steps":[{"op":"set_continuous_stat","stat":"ap","target":"source_character","amount":1000,"duration":"while_condition_true","modifierId":"police-academy-1133-bond-matsuda-ap"}],"reviewNotes":{"rationale":"인연 [마츠다 진페이]가 성립한 자신의 턴 중 AP를 1000 올린다.","sourceText":"【絆［松田陣平］】【自分ターン中】AP＋1000。"}},{"effectId":"card-1133-on-enter-search-police-academy","cardIds":["1133"],"cardNameJa":"萩原研二","cardNameKo":"하기와라 켄지","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[],"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","from":"seen","min":0,"max":1,"optional":true,"saveAs":"selected","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"anyOf":[{"field":"card_name","operator":"name_matches","value":"降谷零"},{"field":"card_name","operator":"name_matches","value":"諸伏景光"},{"field":"card_name","operator":"name_matches","value":"伊達航"},{"field":"card_name","operator":"name_matches","value":"萩原研二"},{"field":"card_name","operator":"name_matches","value":"松田陣平"}]}]},"prompt":"공개하여 패에 추가할 경찰학교 동기 캐릭터를 최대 1장 선택하세요.","displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","operator":"greater_than","value":0},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","operator":"greater_than","value":0}},{"op":"move_unselected_to_zone","to":"remove_area","from":"seen","order":"preserve","selectedVariable":"selected"}],"reviewNotes":{"rationale":"등장 시 덱 위 3장을 확인하고 경찰학교 동기 캐릭터 5종 중 1장까지 공개하여 패에 추가한다. 선택하지 않은 카드는 리무브 에이리어로 옮긴다.","sourceText":"【登場時】自分のデッキの上から3枚を見る。その中からカード名［降谷零］か［諸伏景光］か［伊達航］か［萩原研二］か［松田陣平］を1枚まで公開して手札に加え、残りをリムーブエリアに移す。"}},{"effectId":"card-0911-on-enter-investigate-three-and-grant-keywords","cardIds":["0911"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[],"steps":[{"op":"select_trait","saveAs":"selected_trait","prompt":"상대 덱을 조사할 특징을 하나 지정하세요."},{"op":"investigate_opponent_deck","count":3,"saveAs":"investigated","traitVariable":"selected_trait","destination":"deck_bottom","prompt":"상대는 덱 위 3장을 공개한 뒤 원하는 순서로 덱 아래에 놓습니다."},{"op":"grant_keyword","target":"source_character","keyword":"charge_character","duration":"turn_end","displayNameKo":"돌격[캐릭터]","when":{"fact":"vars.investigated.match_count","operator":"greater_than_or_equal","value":1}},{"op":"grant_keyword","target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격","when":{"fact":"vars.investigated.match_count","operator":"greater_than_or_equal","value":2}},{"op":"grant_keyword","target":"source_character","keyword":"haya","duration":"turn_end","displayNameKo":"신속","when":{"fact":"vars.investigated.match_count","operator":"greater_than_or_equal","value":3}}],"reviewNotes":{"rationale":"등장 시 특징을 하나 지정하고 상대 덱 위 3장을 조사한다. 상대는 공개한 카드를 원하는 순서로 덱 아래에 놓으며, 지정한 특징이 나온 장수에 따라 돌격[캐릭터](1장 이상), 돌격(2장 이상), 신속(3장)을 턴 종료까지 얻는다.","sourceText":"【登場時】特徴を1つ指定し、捜査3（相手はデッキのカードを上から3枚公開し、好きな順番でデッキの下に移す）。指定した特徴を持つカードが公開された枚数に応じて、ターン終了時までこのキャラは以下の能力を持つ。1枚以上：突撃［キャラ］、2枚以上：突撃、3枚以上：迅速。"}},{"effectId":"card-0148-partner-yellow-swift","cardIds":["0148"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[{"fact":"player.partner.color","operator":"equals","value":"yellow"}],"steps":[{"op":"grant_keyword","target":"source_character","keyword":"haya","duration":"turn_end","displayNameKo":"신속"}],"reviewNotes":{"rationale":"파트너 색상이 황이면 등장한 턴부터 바로 추리 또는 액션할 수 있도록 턴 종료까지 신속을 부여한다.","sourceText":"【パートナー黄】迅速。"}},{"effectId":"card-0356-event-stun-or-remove-character","cardIds":["0356"],"cardNameJa":"ヤンチャな5人組","cardNameKo":"장난꾸러기 5인조","trigger":{"event":"event.played","timing":"after"},"conditions":[{"fact":"player.partner.color","operator":"equals","value":"yellow"}],"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"remove_target","when":{"fact":"player.field.character.count","operator":"greater_than_or_equal","value":5},"filter":{"field":"card_type","operator":"equals","value":"character"},"prompt":"리무브할 상대 캐릭터를 최대 1장 선택하세요."},{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"stun_target","when":{"fact":"player.field.character.count","operator":"less_than","value":5},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"not":{"field":"status","operator":"equals","value":"stunned"}}]},"prompt":"스턴할 상대 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"remove_target","to":"remove_area","targetOwner":"opponent","when":{"allOf":[{"fact":"vars.remove_target.count","operator":"greater_than","value":0},{"fact":"player.field.character.count","operator":"greater_than_or_equal","value":5}]}},{"op":"stun_cards","target":"stun_target","when":{"allOf":[{"fact":"vars.stun_target.count","operator":"greater_than","value":0},{"fact":"player.field.character.count","operator":"less_than","value":5}]}}],"reviewNotes":{"rationale":"파트너 황 조건. 상대 현장 캐릭터를 최대 1장 선택한다. 자신의 현장 캐릭터가 5장 이상이면 스턴 상태 여부와 관계없이 해당 캐릭터를 리무브한다. 5장 미만이면 이미 스턴된 캐릭터는 선택할 수 없고, 선택한 캐릭터를 스턴한다. 스턴된 캐릭터가 액티브화될 때 슬립으로 대신 처리하는 전역 규칙은 기존 런타임을 사용한다.","sourceText":"【パートナー黄】相手の現場にいるキャラを1枚まで選び、スタンさせる。（スタン状態のキャラをアクティブにする場合、代わりにスリープさせる）自分の現場にキャラが5枚以上いる場合、代わりにそのキャラをリムーブする。"}},{"effectId":"card-0147-on-enter-discard-hand-remove-ap8000","cardIds":["0147"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"character.entered_field","timing":"after"},"conditions":[{"fact":"player.partner.color","operator":"equals","value":"yellow"},{"fact":"player.hand.count","operator":"greater_than_or_equal","value":1}],"steps":[{"op":"offer_reaction","actor":"controller","reactionId":"card-0147-discard-hand-remove-ap8000","choices":["yes","no"],"saveAs":"remove_choice","prompt":"손패 1장을 리무브하고 AP 8000 이하 캐릭터 1장까지 리무브할까요?"},{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","when":{"fact":"vars.remove_choice","operator":"equals","value":"yes"},"prompt":"비용으로 리무브할 손패 1장을 선택하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.remove_choice","operator":"equals","value":"yes"}},{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"target","when":{"allOf":[{"fact":"vars.remove_choice","operator":"equals","value":"yes"},{"fact":"vars.hand_cost.count","operator":"greater_than","value":0}]},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"less_than_or_equal","value":8000}]},"prompt":"리무브할 AP 8000 이하 캐릭터를 최대 1장 선택하세요."},{"op":"move_cards","from":"target","to":"remove_area","when":{"fact":"vars.target.count","operator":"greater_than","value":0}}],"reviewNotes":{"sourceText":"【파트너 황】【등장 시】 - 패 1장을 리무브할 수 있다. 그렇게 할 경우, AP 8000 이하의 캐릭터 1장까지 선택하여 리무브한다.","rationale":"파트너 황 조건을 만족하는 등장 시 손패 1장을 리무브하는 선택 비용을 지불한 경우, 기본 대상 규칙에 따라 상대 현장의 AP 8000 이하 캐릭터를 최대 1장 리무브한다."}},{"effectId":"card-1162-partner-yellow-charge-character","cardIds":["1162"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"continuous.recalculate","timing":"continuous"},"continuous":true,"conditions":[{"fact":"player.partner.color","operator":"equals","value":"yellow"}],"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge_character","duration":"while_condition_true","modifierId":"police-academy-1162-partner-yellow-charge-character","displayNameKo":"돌격[캐릭터]"}],"reviewNotes":{"sourceText":"【파트너 황】 - 〚돌격 [캐릭터]〛（등장한 턴부터 바로 캐릭터 대상 액션 수행 가능）","rationale":"파트너 색상이 황일 때 이 캐릭터가 상시 돌격[캐릭터]을 갖도록 연속 효과로 처리한다."}},{"effectId":"card-1162-opponent-turn-field-remove-peek-top","cardIds":["1162"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"character.removed_from_field","timing":"after"},"conditions":[{"fact":"turn.is_opponent_turn","operator":"equals","value":true}],"steps":[{"op":"peek_top_cards","count":1,"allowFewer":true,"saveAs":"seen"},{"op":"select_cards","from":"seen","min":0,"max":1,"optional":true,"saveAs":"to_remove","displayVariable":"seen","prompt":"확인한 덱 맨 위 카드를 리무브 에이리어로 옮길까요? 선택하지 않으면 원래 위치로 되돌아갑니다."},{"op":"move_cards","from":"to_remove","to":"remove_area","when":{"fact":"vars.to_remove.count","operator":"greater_than","value":0}},{"op":"return_unselected_to_deck_top","from":"seen","selectedVariable":"to_remove"}],"reviewNotes":{"sourceText":"【상대 턴 중】【현장 리무브 시】 - 자신의 덱에서 맨 위 카드 1장을 확인한다. 그 카드를 리무브 에이리어로 옮길 수 있다. (옮기지 않은 경우, 원래 위치로 되돌린다)","rationale":"상대 턴 중 현장에서 리무브될 때 덱 맨 위 한 장을 비공개로 확인한다. 선택하면 리무브하고, 선택하지 않으면 확인한 카드를 덱 맨 위에 원래 순서대로 복귀시키는 전용 연산을 사용한다."}},{"effectId":"card-1162-hirameki-solution-stun-action-character","cardIds":["1162"],"cardNameJa":"降谷零","cardNameKo":"후루야 레이","trigger":{"event":"evidence.card_removed","timing":"after"},"conditions":[{"fact":"player.case_phase","operator":"equals","value":"solution"}],"steps":[{"op":"stun_action_character"}],"reviewNotes":{"sourceText":"【히라메키】【해결편】 행동 중인 캐릭터를 1장까지 선택하여 스턴시킨다.","rationale":"해결편 중 이 카드가 증거에서 리무브되면, 해당 증거 제거를 유발한 진행 중 액션의 캐릭터를 스턴한다. 증거 제거 이벤트 문맥에 액션 캐릭터 인스턴스를 전달해 대상을 특정한다."}},{"effectId":"card-1164-case-solution-discard-hand","cardIds":["1164"],"cardNameJa":"警察学校の風呂掃除","cardNameKo":"경찰학교의 목욕탕 청소","trigger":{"event":"case.solution_entered","timing":"after"},"conditions":[{"fact":"player.hand.count","operator":"greater_than_or_equal","value":1}],"steps":[{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","prompt":"사건이 해결편이 되었으므로 손패 1장을 리무브하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area"}],"reviewNotes":{"sourceText":"이 사건이 해결편이 되었을 때, 나는 패 1장을 리무브한다.","rationale":"PR320 사건이 사건편에서 해결편으로 전환되는 시점에 손패가 있을 경우 1장을 필수로 선택해 리무브한다."}},{"effectId":"card-1164-police-academy-case-effect","cardIds":["1164"],"cardNameJa":"警察学校の風呂掃除","cardNameKo":"경찰학교의 목욕탕 청소","trigger":{"event":"case.activated_ability","timing":"after"},"activationTiming":"turn","activationLabelKo":"경찰학교의 목욕탕 청소 효과","oncePerTurn":true,"conditions":[{"fact":"player.case_phase","operator":"equals","value":"solution"},{"fact":"player.field.has_card_name","operator":"equals","value":"降谷零"},{"fact":"player.evidence.facedown_count","operator":"greater_than_or_equal","value":2}],"steps":[{"op":"select_cards","from":"evidence_area","min":2,"max":2,"optional":false,"saveAs":"evidence_to_flip","filter":{"field":"face_up","operator":"equals","value":false},"prompt":"앞면으로 뒤집을 뒷면 증거 2장을 선택하세요."},{"op":"flip_evidence","from":"vars.evidence_to_flip","count":2},{"op":"peek_top_cards","count":2,"allowFewer":true,"saveAs":"seen"},{"op":"select_cards","from":"seen","min":0,"max":1,"optional":true,"saveAs":"selected","displayVariable":"seen","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"anyOf":[{"field":"card_name","operator":"name_matches","value":"降谷零"},{"field":"card_name","operator":"name_matches","value":"諸伏景光"},{"field":"card_name","operator":"name_matches","value":"伊達航"},{"field":"card_name","operator":"name_matches","value":"萩原研二"},{"field":"card_name","operator":"name_matches","value":"松田陣平"}]}]},"prompt":"공개하여 패에 추가할 경찰학교 동기 캐릭터를 최대 1장 선택하세요."},{"op":"reveal_cards","from":"selected","to":["opponent"],"awaitAcknowledgement":true,"when":{"fact":"vars.selected.count","operator":"greater_than","value":0}},{"op":"move_cards","from":"selected","to":"hand","when":{"fact":"vars.selected.count","operator":"greater_than","value":0}},{"op":"move_unselected_to_zone","from":"seen","to":"remove_area","selectedVariable":"selected","order":"preserve"}],"reviewNotes":{"sourceText":"【해결편】【선언】【턴 1】〚뒷면인 증거 2개를 앞면으로 뒤집는다〛 - 내 덱의 카드를 위에서 2장 확인한다. 그 중에서 〚카드명 [후루야 레이] 또는 [모로후시 히로미츠] 또는 [다테 와타루] 또는 [하기와라 켄지] 또는 [마츠다 진페이]〛 중 1장까지 공개하여 패에 추가하고, 나머지는 리무브 에이리어로 옮긴다. 이 능력은 자신의 현장에 〚카드명 [후루야 레이]〛가 있을 때 선언할 수 있다.","rationale":"해결편에서 턴 1회, 뒷면 증거 2장을 선택해 앞면으로 바꾼 뒤 덱 위 2장을 확인한다. 경찰학교 동기 캐릭터를 최대 1장 공개하여 손패에 넣고 나머지는 리무브한다. 후루야 레이의 현장 존재 조건을 활성화 가능 조건으로 검사."}},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"cardIds":["1111"],"trigger":{"event":"player.turn_ended","timing":"after"},"effectId":"card-1111-end-turn-draw-if-original-abilityless-character","conditions":[{"fact":"player.field.has_original_abilityless_character","value":true,"operator":"equals"}],"oncePerTurn":true},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"턴 종료 시까지 레벨을 1 낮출 상대 캐릭터를 최대 1장 선택하세요.","saveAs":"level_target","optional":true},{"op":"modify_stat","stat":"level","when":{"fact":"vars.level_target.count","value":0,"operator":"greater_than"},"amount":-1,"target":"vars.level_target","duration":"turn_end"}],"cardIds":["1111"],"trigger":{"event":"character.entered_field","scope":"field_watch","timing":"after"},"effectId":"card-1111-own-turn-abilityless-entry-opponent-level-minus-one","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"entry.controller_is_source_controller","value":true,"operator":"equals"},{"fact":"entry.source.has_original_abilityless_character","value":true,"operator":"equals"}]},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":1,"from":"hand","prompt":"비용으로 손패 1장을 선택해 리무브하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":9,"operator":"less_than_or_equal"}]},"prompt":"리무브할 레벨 9 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"target","optional":true},{"op":"move_cards","to":"remove_area","from":"target","when":{"fact":"vars.target.count","value":0,"operator":"greater_than"}}],"cardIds":["1111"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1111-activated-discard-hand-remove-level-nine-character","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"player.hand.count","value":1,"operator":"greater_than_or_equal"}],"oncePerTurn":true,"activationLabelKo":"슬립 · 손패 1장 리무브 · 레벨 9 이하 캐릭터 리무브"},{"steps":[{"op":"pay_cost","cost":"sleep_source_character"},{"op":"select_cards","max":1,"min":0,"from":"hand","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"anyOf":[{"field":"card_name","value":"宮野エレーナ","operator":"name_matches"},{"field":"card_name","value":"宮野志保","operator":"name_matches"},{"field":"card_name","value":"宮野明美","operator":"name_matches"}]},{"field":"level","value":7,"operator":"less_than_or_equal"}]},"prompt":"손패에서 미야노 엘레나, 미야노 시호, 미야노 아케미 중 1장까지 선택해 등장시킬 수 있습니다.","saveAs":"deployment","optional":true},{"op":"calculate_switch_count","saveAs":"switch_needed","deploymentVariable":"vars.deployment"},{"op":"select_cards","max":0,"min":0,"from":"field","when":{"fact":"vars.switch_needed","value":0,"operator":"greater_than"},"filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"현장이 가득 찼습니다. 등장 자리를 만들기 위해 자신의 현장 캐릭터를 리무브하세요.","saveAs":"switch_targets","maxFrom":"vars.switch_needed","minFrom":"vars.switch_needed","optional":true},{"op":"move_cards","to":"remove_area","from":"switch_targets","when":{"fact":"vars.switch_targets.count","value":0,"operator":"greater_than"}},{"op":"move_cards","to":"field","from":"deployment","when":{"fact":"vars.deployment.count","value":0,"operator":"greater_than"},"entryMethod":"character_ability"}],"cardIds":["0894"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-0894-file-five-sleep-deploy-miyano-family","conditions":[{"fact":"player.file.count","value":5,"operator":"greater_than_or_equal"}],"oncePerTurn":true,"activationLabelKo":"FILE5 · 슬립 · 손패의 미야노 가족 등장"},{"steps":[{"op":"draw_cards","count":1,"destination":"hand"},{"op":"select_cards","max":1,"min":0,"from":"opponent_field","filter":{"field":"card_type","value":"character","operator":"equals"},"prompt":"스턴시킬 상대 캐릭터를 최대 1장 선택하세요.","saveAs":"stun_target","optional":true},{"op":"stun_cards","when":{"fact":"vars.stun_target.count","value":0,"operator":"greater_than"},"target":"vars.stun_target"}],"cardIds":["0896"],"trigger":{"event":"player.turn_ended","timing":"after"},"effectId":"card-0896-end-turn-level-seven-three-draw-stun","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"player.field.count_level_7","value":3,"operator":"greater_than_or_equal"}],"oncePerTurn":true},{"steps":[{"op":"offer_reaction","actor":"controller","prompt":"이 캐릭터를 슬립시키고 손패 1장과 FILE 맨 위의 일반 카드 1장을 리무브해도 될까요? 그렇게 하면 슬립/스턴 상태이며 레벨 8 이하인 캐릭터를 덱 맨 아래로 옮깁니다.","saveAs":"file8_choice","choices":["yes","no"],"reactionId":"card-0896-file8-on-enter-cost"},{"op":"pay_cost","cost":"sleep_source_character","when":{"fact":"vars.file8_choice","value":"yes","operator":"equals"}},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"fact":"vars.file8_choice","value":"yes","operator":"equals"},"prompt":"비용으로 손패 1장을 선택해 리무브하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"fact":"vars.file8_choice","value":"yes","operator":"equals"}},{"op":"move_top_file_cards","to":"remove_area","when":{"fact":"vars.file8_choice","value":"yes","operator":"equals"},"count":1},{"op":"select_cards","max":1,"min":0,"from":"both_fields","when":{"fact":"vars.file8_choice","value":"yes","operator":"equals"},"filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":8,"operator":"less_than_or_equal"},{"anyOf":[{"field":"status","value":"rested","operator":"equals"},{"field":"status","value":"stunned","operator":"equals"}]}]},"prompt":"덱 맨 아래로 옮길, 레벨 8 이하의 슬립 또는 스턴 상태 캐릭터를 최대 1장 선택하세요.","saveAs":"bottom_target","optional":true},{"op":"move_cards","to":"deck_bottom","from":"bottom_target","when":{"allOf":[{"fact":"vars.file8_choice","value":"yes","operator":"equals"},{"fact":"vars.bottom_target.count","value":0,"operator":"greater_than"}]}}],"cardIds":["0896"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0896-file-eight-on-enter-sleep-discard-return-stunned-or-rested","conditions":[{"fact":"player.file.count","value":8,"operator":"greater_than_or_equal"},{"fact":"player.hand.count","value":1,"operator":"greater_than_or_equal"},{"fact":"source.is_active","value":true,"operator":"equals"}]},{"steps":[{"op":"set_continuous_stat","stat":"level","amount":2,"target":"source_character","duration":"while_condition_true","modifierId":"miyano-akemi-1055-solution-level-plus-two"}],"cardIds":["1055"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-1055-solution-continuous-level-plus-two","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"}],"continuous":true},{"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge_case","duration":"turn_end","displayNameKo":"돌격[사건]"}],"cardIds":["1055"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-1055-on-enter-level-seven-three-grant-charge-case","conditions":[{"fact":"player.field.count_level_7","value":3,"operator":"greater_than_or_equal"}]},{"steps":[{"op":"set_continuous_stat","stat":"level","amount":3,"target":"source_character","duration":"while_condition_true","modifierId":"miyano-akemi-0888-solution-level-plus-three"}],"cardIds":["0888"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-0888-solution-continuous-level-plus-three","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"}],"continuous":true},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","prompt":"공개하여 패에 넣을 카드 1장을 선택할 수 있습니다. 선택하지 않으면 공개한 카드는 전부 리무브 에이리어로 이동합니다.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_zone","to":"remove_area","from":"seen","selectedVariable":"selected"},{"op":"refill_deck_from_remove_area","when":{"fact":"player.deck.count","value":4,"operator":"less_than"},"shuffle":true,"includeRemoveArea":true,"includeRemainingDeck":true},{"op":"select_cards","max":1,"min":1,"from":"hand","when":{"allOf":[{"fact":"vars.selected.count","value":0,"operator":"greater_than"},{"fact":"vars.selected.is_miyano_search_exempt","value":false,"operator":"equals"}]},"prompt":"모로보시 다이/미야노 시호/미야노 엘레나/미야노 아츠시 이외의 카드를 패에 추가했으므로, 손패 1장을 리무브하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost","when":{"allOf":[{"fact":"vars.selected.count","value":0,"operator":"greater_than"},{"fact":"vars.selected.is_miyano_search_exempt","value":false,"operator":"equals"}]}}],"cardIds":["0888"],"trigger":{"event":"character.entered_field","timing":"after"},"effectId":"card-0888-on-enter-look-three-add-one-remove-rest-and-discard-if-not-family"},{"steps":[{"op":"set_continuous_stat","stat":"level","amount":-2,"target":"source_character","duration":"while_condition_true","modifierId":"miyano-shiho-akemi-1217-solution-level-minus-two"}],"cardIds":["1217"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-1217-solution-own-turn-continuous-level-minus-two","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"continuous":true},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"equals"},{"anyOf":[{"field":"status","value":"active","operator":"equals"},{"field":"status","value":"rested","operator":"equals"}]}]},"prompt":"자신의 현장에서 레벨 7의 액티브 또는 슬립 상태 캐릭터 1장을 선택해 스턴시키세요.","saveAs":"stun_cost","optional":false,"targetController":"self"},{"op":"stun_cards","target":"vars.stun_cost"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":9,"operator":"less_than_or_equal"}]},"prompt":"리무브할 레벨 9 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"remove_target","optional":true},{"op":"move_cards","to":"remove_area","from":"remove_target","when":{"fact":"vars.remove_target.count","value":0,"operator":"greater_than"}}],"cardIds":["1217"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1217-partner-red-activated-stun-level-seven-then-remove-level-nine","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"},{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"player.field.count_level_7_active_or_rested","value":1,"operator":"greater_than_or_equal"}],"oncePerTurn":true,"activationLabelKo":"레벨 7 캐릭터 스턴 · 레벨 9 이하 캐릭터 리무브"},{"steps":[{"op":"draw_cards","count":2,"destination":"hand"},{"op":"select_cards","max":1,"min":1,"from":"hand","prompt":"손패 1장을 선택해 리무브하세요.","saveAs":"hand_cost","optional":false},{"op":"move_cards","to":"remove_area","from":"hand_cost"}],"cardIds":["1217"],"trigger":{"event":"player.turn_ended","timing":"after"},"effectId":"card-1217-end-turn-if-own-stunned-draw-two-discard-one","conditions":[{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"},{"fact":"player.field.has_stunned_character","value":true,"operator":"equals"}],"oncePerTurn":true,"allowPartnerArea":true},{"steps":[{"op":"set_continuous_stat","stat":"level","amount":1,"target":"source_character","duration":"while_condition_true","modifierId":"miyano-elena-1227-solution-level-plus-one"}],"cardIds":["1227"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-1227-solution-continuous-level-plus-one","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"}],"continuous":true},{"steps":[{"op":"select_cards","max":1,"min":1,"from":"field","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"level","value":7,"operator":"equals"},{"field":"status","value":"active","operator":"equals"}]},"prompt":"자신의 현장에서 레벨 7의 액티브 상태 캐릭터 1장을 선택해 스턴시키세요.","saveAs":"stun_cost","optional":false,"targetController":"self"},{"op":"stun_cards","target":"vars.stun_cost"},{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"ap_current","value":{"fact":"vars.stun_cost.0.card.ap_current"},"operator":"less_than_or_equal"}]},"prompt":"방금 스턴시킨 캐릭터의 현재 AP 이하인 캐릭터를 최대 1장 선택해 리무브하세요.","saveAs":"remove_target","optional":true},{"op":"move_cards","to":"remove_area","from":"remove_target","when":{"fact":"vars.remove_target.count","value":0,"operator":"greater_than"}}],"cardIds":["1227"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1227-partner-red-solution-stun-active-level-seven-remove-at-most-equal-ap","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"},{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"player.field.count_level_7_active","value":1,"operator":"greater_than_or_equal"}],"oncePerTurn":true,"activationLabelKo":"레벨 7 액티브 캐릭터 스턴 · 그 캐릭터 이하 AP 리무브"},{"steps":[{"op":"set_continuous_stat","stat":"level","amount":-1,"target":"source_character","duration":"while_condition_true","modifierId":"miyano-atsushi-1228-solution-level-minus-one"}],"cardIds":["1228"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-1228-solution-own-turn-continuous-level-minus-one","conditions":[{"fact":"player.case_phase","value":"solution","operator":"equals"},{"fact":"turn.is_source_controller_turn","value":true,"operator":"equals"}],"continuous":true},{"steps":[{"op":"select_cards","max":1,"min":0,"from":"both_fields","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"field":"ap_current","value":8000,"operator":"less_than_or_equal"}]},"prompt":"리무브할 AP 8000 이하 캐릭터를 최대 1장 선택하세요.","saveAs":"remove_target","optional":true},{"op":"move_cards","to":"remove_area","from":"remove_target","when":{"fact":"vars.remove_target.count","value":0,"operator":"greater_than"}}],"cardIds":["1228"],"trigger":{"event":"character.activated_ability","timing":"after"},"effectId":"card-1228-activated-remove-ap-eight-thousand-rested-or-stunned-source","oncePerTurn":true,"activationTiming":"any","activationLabelKo":"AP 8000 이하 캐릭터 리무브","allowRestedSource":true,"allowStunnedSource":true,"requiresRestedOrStunnedSource":true},{"steps":[{"op":"peek_top_cards","count":3,"saveAs":"seen","allowFewer":true},{"op":"select_cards","max":1,"min":0,"from":"seen","filter":{"allOf":[{"field":"card_type","value":"character","operator":"equals"},{"anyOf":[{"field":"card_name","value":"宮野エレーナ","operator":"name_matches"},{"field":"card_name","value":"宮野明美","operator":"name_matches"},{"field":"card_name","value":"宮野志保","operator":"name_matches"}]}]},"prompt":"공개하여 패에 추가할 미야노 엘레나/미야노 아케미/미야노 시호 중 1장까지 선택하세요.","saveAs":"selected","optional":true,"displayVariable":"seen"},{"op":"reveal_cards","to":["opponent"],"from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"},"awaitAcknowledgement":true},{"op":"move_cards","to":"hand","from":"selected","when":{"fact":"vars.selected.count","value":0,"operator":"greater_than"}},{"op":"move_unselected_to_zone","to":"remove_area","from":"seen","selectedVariable":"selected"},{"op":"refill_deck_from_remove_area","when":{"fact":"player.deck.count","value":4,"operator":"less_than"},"shuffle":true,"includeRemoveArea":true,"includeRemainingDeck":true}],"cardIds":["1228"],"trigger":{"event":"character.removed_from_field","timing":"after"},"effectId":"card-1228-partner-red-opponent-turn-removed-look-three-miyano-recover","conditions":[{"fact":"player.partner.color","value":"red","operator":"equals"},{"fact":"turn.is_opponent_turn","value":true,"operator":"equals"}]},{"steps":[{"op":"set_continuous_keyword","target":"source_character","keyword":"charge_character","duration":"while_condition_true","modifierId":"miyano-akemi-1055-intrinsic-charge-character"}],"cardIds":["1055"],"trigger":{"event":"continuous.recalculate","timing":"continuous"},"effectId":"card-1055-intrinsic-charge-character","cardNameJa":"宮野明美","cardNameKo":"미야노 아케미","conditions":[],"continuous":true},{"effectId":"card-0632-mislead-one","cardIds":["0632"],"cardNameJa":"灰原哀","cardNameKo":"하이바라 아이","trigger":{"event":"character.entered_field","timing":"after"},"steps":[{"op":"set_mislead_value","target":"source_character","value":1,"duration":"while_in_field"}],"conditions":[]},{"effectId":"card-0632-partner-blue-on-enter-choice","cardIds":["0632"],"cardNameJa":"灰原哀","cardNameKo":"하이바라 아이","trigger":{"event":"character.entered_field","timing":"after"},"steps":[{"op":"offer_reaction","actor":"controller","prompt":"파트너가 청입니다. 등장 효과를 하나 선택하세요.","saveAs":"mode","choices":["돌격 부여","상대 캐릭터 패로","2장 드로우"],"reactionId":"card-0632-on-enter-mode"},{"op":"grant_keyword","target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격","when":{"fact":"vars.mode","operator":"equals","value":"돌격 부여"}},{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"bounce_target","when":{"fact":"vars.mode","operator":"equals","value":"상대 캐릭터 패로"},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"level","operator":"less_than_or_equal","value":7}]},"prompt":"상대 현장에서 레벨 7 이하 캐릭터를 최대 1장 선택해 패로 옮기세요."},{"op":"move_cards","from":"bounce_target","to":"hand","when":{"fact":"vars.bounce_target.count","operator":"greater_than","value":0}},{"op":"draw_cards","count":2,"destination":"hand","when":{"fact":"vars.mode","operator":"equals","value":"2장 드로우"}}],"conditions":[{"fact":"player.partner.color","operator":"equals","value":"blue"}]},{"effectId":"card-0012-on-enter-look-four-blue","cardIds":["0012"],"cardNameJa":"灰原哀","cardNameKo":"하이바라 아이","trigger":{"event":"character.entered_field","timing":"after"},"steps":[{"op":"peek_top_cards","count":4,"saveAs":"seen","allowFewer":true},{"op":"select_cards","from":"seen","min":0,"max":1,"optional":true,"saveAs":"selected","displayVariable":"seen","filter":{"allOf":[{"field":"color","operator":"equals","value":"blue"}]},"prompt":"공개해 패에 추가할 청색 카드를 최대 1장 선택하세요."},{"op":"reveal_cards","from":"selected","to":["opponent"],"when":{"fact":"vars.selected.count","operator":"greater_than","value":0},"awaitAcknowledgement":true},{"op":"move_cards","from":"selected","to":"hand","when":{"fact":"vars.selected.count","operator":"greater_than","value":0}},{"op":"move_unselected_to_zone","from":"seen","to":"deck_bottom","selectedVariable":"vars.selected","order":"player_choice"},{"op":"select_cards","from":"hand","min":1,"max":1,"optional":false,"saveAs":"hand_cost","when":{"fact":"vars.selected.count","operator":"greater_than","value":0},"prompt":"카드를 패에 추가했으므로 리무브할 손패 1장을 선택하세요."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.selected.count","operator":"greater_than","value":0}}],"conditions":[]},{"effectId":"card-0012-hirameki-draw","cardIds":["0012"],"cardNameJa":"灰原哀","cardNameKo":"하이바라 아이","trigger":{"event":"evidence.card_removed","timing":"after"},"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"conditions":[]},{"effectId":"card-1175-file-five-entry-charge","cardIds":["1175"],"cardNameJa":"吉田歩美","cardNameKo":"요시다 아유미","trigger":{"event":"character.entered_field","timing":"after"},"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge","duration":"turn_end","displayNameKo":"돌격"}],"conditions":[{"fact":"player.file.count","operator":"greater_than_or_equal","value":5}]},{"effectId":"card-1175-on-disguise-rested-remove-draw","cardIds":["1175"],"cardNameJa":"吉田歩美","cardNameKo":"요시다 아유미","trigger":{"event":"character.disguised","timing":"after"},"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"rested_target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"status","operator":"equals","value":"rested"},{"field":"level","operator":"less_than_or_equal","value":7}]},"prompt":"상대 현장에서 슬립 상태이며 레벨 7 이하인 캐릭터를 최대 1장 선택해 리무브하세요."},{"op":"move_cards","from":"rested_target","to":"remove_area","when":{"fact":"vars.rested_target.count","operator":"greater_than","value":0}},{"op":"draw_cards","count":1,"destination":"hand"}],"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.field.count_distinct_name_level_trait.4.소년탐정단","operator":"greater_than_or_equal","value":3}]},{"effectId":"card-1176-file-five-entry-charge-character","cardIds":["1176"],"cardNameJa":"小嶋元太","cardNameKo":"코지마 겐타","trigger":{"event":"character.entered_field","timing":"after"},"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge_character","duration":"turn_end","displayNameKo":"돌격[캐릭터]"}],"conditions":[{"fact":"player.file.count","operator":"greater_than_or_equal","value":5}]},{"effectId":"card-1177-file-five-entry-charge-character","cardIds":["1177"],"cardNameJa":"円谷光彦","cardNameKo":"츠부라야 미츠히코","trigger":{"event":"character.entered_field","timing":"after"},"steps":[{"op":"grant_keyword","target":"source_character","keyword":"charge_character","duration":"turn_end","displayNameKo":"돌격[캐릭터]"}],"conditions":[{"fact":"player.file.count","operator":"greater_than_or_equal","value":5}]},{"effectId":"card-0489-partner-blue-on-enter-discard-remove","cardIds":["0489"],"cardNameJa":"江戸川コナン","cardNameKo":"에도가와 코난","trigger":{"event":"character.entered_field","timing":"after"},"steps":[{"op":"select_cards","from":"hand","min":0,"max":1,"optional":true,"saveAs":"hand_cost","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"trait","operator":"has_trait","value":"소년탐정단"}]},"prompt":"패에서 특징 [소년탐정단] 캐릭터 1장을 선택해 리무브할 수 있습니다."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.hand_cost.count","operator":"greater_than","value":0}},{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"remove_target","when":{"fact":"vars.hand_cost.count","operator":"greater_than","value":0},"filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"less_than_or_equal","value":8000}]},"prompt":"상대 현장에서 AP 8000 이하 캐릭터를 최대 1장 선택해 리무브하세요."},{"op":"move_cards","from":"remove_target","to":"remove_area","when":{"fact":"vars.remove_target.count","operator":"greater_than","value":0}}],"conditions":[{"fact":"player.partner.color","operator":"equals","value":"blue"}]},{"effectId":"card-0489-turn-end-draw-three-detective-boys","cardIds":["0489"],"cardNameJa":"江戸川コナン","cardNameKo":"에도가와 코난","trigger":{"event":"player.turn_ended","scope":"field_watch","timing":"after"},"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"conditions":[{"fact":"player.field.count_trait.소년탐정단","operator":"greater_than_or_equal","value":3},{"fact":"turn.is_source_controller_turn","operator":"equals","value":true}],"scope":"field_watch","oncePerTurn":true},{"effectId":"card-0511-next-hint-blue-character-entered_field","cardIds":["0511"],"cardNameJa":"江戸川コナン＆工藤新一","cardNameKo":"에도가와 코난&쿠도 신이치","trigger":{"event":"character.entered_field","scope":"field_watch","timing":"after"},"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"bottom_target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"less_than_or_equal","value":8000}]},"prompt":"상대 현장에서 AP 8000 이하 캐릭터를 최대 1장 선택해 덱 맨 아래로 옮기세요."},{"op":"move_cards","from":"bottom_target","to":"deck_bottom","when":{"fact":"vars.bottom_target.count","operator":"greater_than","value":0}}],"conditions":[{"fact":"player.partner.color","operator":"equals","value":"blue"},{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"entry.method","operator":"equals","value":"next_hint"},{"fact":"entry.source.color","operator":"equals","value":"blue"}],"scope":"field_watch","oncePerTurn":true},{"effectId":"card-0511-next-hint-blue-event-played","cardIds":["0511"],"cardNameJa":"江戸川コナン＆工藤新一","cardNameKo":"에도가와 코난&쿠도 신이치","trigger":{"event":"event.played","scope":"field_watch","timing":"after"},"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"bottom_target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"less_than_or_equal","value":8000}]},"prompt":"상대 현장에서 AP 8000 이하 캐릭터를 최대 1장 선택해 덱 맨 아래로 옮기세요."},{"op":"move_cards","from":"bottom_target","to":"deck_bottom","when":{"fact":"vars.bottom_target.count","operator":"greater_than","value":0}}],"conditions":[{"fact":"player.partner.color","operator":"equals","value":"blue"},{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"entry.method","operator":"equals","value":"next_hint"},{"fact":"entry.source.color","operator":"equals","value":"blue"}],"scope":"field_watch","oncePerTurn":true},{"effectId":"card-0511-activated-force-guard","cardIds":["0511"],"cardNameJa":"江戸川コナン＆工藤新一","cardNameKo":"에도가와 코난&쿠도 신이치","trigger":{"event":"character.activated_ability","timing":"after"},"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"forced_guard_target","filter":{"field":"card_type","operator":"equals","value":"character"},"prompt":"상대 현장 캐릭터를 최대 1장 선택하세요. 선택한 캐릭터는 가드할 수 있다면 반드시 가드해야 합니다."},{"op":"grant_keyword","target":"vars.forced_guard_target","keyword":"must_guard","duration":"turn_end","displayNameKo":"가드 가능 시 반드시 가드"}],"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true}],"allowPartnerArea":true,"allowRestedSource":true,"oncePerTurn":true},{"effectId":"card-0018-event-six-look-deploy-two","cardIds":["0018"],"cardNameJa":"少年探偵団","cardNameKo":"소년탐정단","trigger":{"event":"event.played","timing":"after"},"steps":[{"op":"select_cards","from":"hand","min":0,"max":1,"optional":true,"saveAs":"hand_cost","prompt":"리무브할 손패 1장을 선택할 수 있습니다."},{"op":"move_cards","from":"hand_cost","to":"remove_area","when":{"fact":"vars.hand_cost.count","operator":"greater_than","value":0}},{"op":"peek_top_cards","count":6,"saveAs":"seen","allowFewer":true},{"op":"select_cards","from":"seen","min":0,"max":2,"optional":true,"saveAs":"deployment","displayVariable":"seen","uniqueBy":"card_name","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"trait","operator":"has_trait","value":"소년탐정단"},{"field":"level","operator":"less_than_or_equal","value":4}]},"prompt":"공개한 카드 중 레벨 4 이하의 소년탐정단 캐릭터를 서로 다른 카드명으로 최대 2장 선택해 등장시키세요."},{"op":"calculate_switch_count","deploymentVariable":"vars.deployment","saveAs":"switch_needed"},{"op":"select_cards","from":"field","min":0,"max":0,"minFrom":"vars.switch_needed","maxFrom":"vars.switch_needed","optional":true,"saveAs":"switch_targets","when":{"fact":"vars.switch_needed","operator":"greater_than","value":0},"filter":{"field":"card_type","operator":"equals","value":"character"},"prompt":"등장 공간을 만들기 위해 자신의 현장 캐릭터를 필요한 수만큼 선택해 리무브하세요."},{"op":"move_cards","from":"switch_targets","to":"remove_area","when":{"fact":"vars.switch_targets.count","operator":"greater_than","value":0}},{"op":"move_cards","from":"deployment","to":"field","when":{"fact":"vars.deployment.count","operator":"greater_than","value":0},"entryMethod":"event_effect"},{"op":"move_unselected_to_zone","from":"seen","to":"deck_bottom","selectedVariable":"vars.deployment","order":"shuffle"}],"conditions":[{"fact":"player.partner.color","operator":"equals","value":"blue"}]},{"effectId":"card-1185-event-deploy-and-recover-distinct-level4-detective-boys","cardIds":["1185"],"cardNameJa":"五人囃子","cardNameKo":"다섯 명의 음악대","trigger":{"event":"event.played","timing":"after"},"steps":[{"op":"select_cards","from":"remove_area","min":0,"max":3,"optional":true,"saveAs":"selected","uniqueBy":"card_name","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"trait","operator":"has_trait","value":"소년탐정단"},{"field":"level","operator":"equals","value":4}]},"prompt":"리무브 에이리어에서 서로 다른 카드명의 레벨 4 소년탐정단 캐릭터를 최대 3장 선택하세요."},{"op":"select_cards","from":"vars.selected","min":0,"max":1,"optional":true,"saveAs":"active_deployment","prompt":"선택한 카드 중 액티브 상태로 등장시킬 캐릭터를 최대 1장 선택하세요."},{"op":"calculate_switch_count","deploymentVariable":"vars.active_deployment","saveAs":"active_switch_needed"},{"op":"select_cards","from":"field","min":0,"max":0,"minFrom":"vars.active_switch_needed","maxFrom":"vars.active_switch_needed","optional":true,"saveAs":"active_switch_targets","when":{"fact":"vars.active_switch_needed","operator":"greater_than","value":0},"filter":{"field":"card_type","operator":"equals","value":"character"},"prompt":"액티브 등장 공간을 만들기 위해 자신의 현장 캐릭터를 리무브하세요."},{"op":"move_cards","from":"active_switch_targets","to":"remove_area","when":{"fact":"vars.active_switch_targets.count","operator":"greater_than","value":0}},{"op":"move_cards","from":"active_deployment","to":"field","when":{"fact":"vars.active_deployment.count","operator":"greater_than","value":0},"entryMethod":"event_effect"},{"op":"select_cards","from":"vars.selected","min":0,"max":1,"optional":true,"saveAs":"rested_deployment","excludeVariables":["vars.active_deployment"],"prompt":"남은 카드 중 슬립 상태로 등장시킬 캐릭터를 최대 1장 선택하세요."},{"op":"calculate_switch_count","deploymentVariable":"vars.rested_deployment","saveAs":"rested_switch_needed"},{"op":"select_cards","from":"field","min":0,"max":0,"minFrom":"vars.rested_switch_needed","maxFrom":"vars.rested_switch_needed","optional":true,"saveAs":"rested_switch_targets","when":{"fact":"vars.rested_switch_needed","operator":"greater_than","value":0},"filter":{"field":"card_type","operator":"equals","value":"character"},"prompt":"슬립 등장 공간을 만들기 위해 자신의 현장 캐릭터를 리무브하세요."},{"op":"move_cards","from":"rested_switch_targets","to":"remove_area","when":{"fact":"vars.rested_switch_targets.count","operator":"greater_than","value":0}},{"op":"move_cards","from":"rested_deployment","to":"field","when":{"fact":"vars.rested_deployment.count","operator":"greater_than","value":0},"entryMethod":"event_effect","rested":true},{"op":"move_unselected_to_zone","from":"vars.selected","to":"hand","selectedVariables":["vars.active_deployment","vars.rested_deployment"],"order":"preserve"}],"conditions":[]},{"effectId":"card-1171-partner-blue-level4-entry-remove-ap8000","cardIds":["1171"],"cardNameJa":"灰原哀","cardNameKo":"하이바라 아이","trigger":{"event":"character.entered_field","scope":"field_watch","timing":"after"},"steps":[{"op":"select_cards","from":"opponent_field","min":0,"max":1,"optional":true,"saveAs":"remove_target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"ap_current","operator":"less_than_or_equal","value":8000}]},"prompt":"상대 현장에서 AP 8000 이하 캐릭터를 최대 1장 선택해 리무브하세요."},{"op":"move_cards","from":"remove_target","to":"remove_area","when":{"fact":"vars.remove_target.count","operator":"greater_than","value":0}}],"conditions":[{"fact":"player.partner.color","operator":"equals","value":"blue"},{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"entry.source.level","operator":"equals","value":4},{"fact":"entry.source.has_trait.少年探偵団","operator":"equals","value":true}],"scope":"field_watch","oncePerTurn":true},{"effectId":"card-1171-activated-remove-top-three-level-minus-four","cardIds":["1171"],"cardNameJa":"灰原哀","cardNameKo":"하이바라 아이","trigger":{"event":"character.activated_ability","timing":"after"},"steps":[{"op":"peek_top_cards","count":3,"saveAs":"deck_cost"},{"op":"move_cards","from":"deck_cost","to":"remove_area"},{"op":"modify_stat","target":"source_character","stat":"level","amount":-4,"duration":"turn_end","stacking":"additive"}],"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.deck.count","operator":"greater_than_or_equal","value":3}],"allowRestedSource":true,"oncePerTurn":true,"activationLabelKo":"덱 위 3장 리무브: 레벨 -4"},{"effectId":"card-1171-activated-sleep-level4-detective-boys-ap-plus2000","cardIds":["1171"],"cardNameJa":"灰原哀","cardNameKo":"하이바라 아이","trigger":{"event":"character.activated_ability","timing":"after"},"steps":[{"op":"select_cards","from":"field","min":0,"max":1,"optional":true,"saveAs":"ap_target","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"level","operator":"equals","value":4},{"field":"trait","operator":"has_trait","value":"소년탐정단"}]},"prompt":"자신의 현장에서 레벨 4 소년탐정단 캐릭터를 최대 1장 선택하세요."},{"op":"pay_cost","cost":"sleep_source_character"},{"op":"modify_stat","target":"vars.ap_target","stat":"ap","amount":2000,"duration":"turn_end","stacking":"additive","when":{"fact":"vars.ap_target.count","operator":"greater_than","value":0}}],"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"source.is_active","operator":"equals","value":true}],"activationLabelKo":"슬립: 레벨 4 소년탐정단 캐릭터 AP +2000"},{"effectId":"card-0186-event-grant-charge-case-and-draw-on-action","cardIds":["0186"],"cardNameJa":"少年探偵団の活躍","cardNameKo":"소년탐정단의 활약","trigger":{"event":"event.played","timing":"after"},"steps":[{"op":"select_cards","from":"field","min":0,"max":5,"optional":true,"saveAs":"targets","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"character"},{"field":"trait","operator":"has_trait","value":"소년탐정단"},{"field":"level","operator":"less_than_or_equal","value":5}]},"prompt":"자신의 현장에서 레벨 5 이하 소년탐정단 캐릭터를 원하는 수만큼 선택하세요."},{"op":"grant_keyword","target":"vars.targets","keyword":"charge_case","duration":"turn_end","displayNameKo":"돌격[사건]","when":{"fact":"vars.targets.count","operator":"greater_than","value":0}},{"op":"grant_keyword","target":"vars.targets","keyword":"draw_on_action","duration":"turn_end","displayNameKo":"액션 시 카드 1장 드로우","when":{"fact":"vars.targets.count","operator":"greater_than","value":0}}],"conditions":[]},{"effectId":"detective-boys-temporary-draw-on-action","cardIds":["0004","0007","0010","0011","0012","0017","0092","0098","0099","0100","0101","0161","0179","0183","0259","0262","0268","0274","0279","0410","0414","0491","0492","0494","0495","0496","0516","0519","0524","0526","0620","0631","0728","0742","0956","0957","0959","0961","0962","1175","1176","1177"],"cardNameJa":"少年探偵団メンバー","cardNameKo":"소년탐정단 캐릭터","trigger":{"event":"character.acted","scope":"field_watch","timing":"after"},"steps":[{"op":"draw_cards","count":1,"destination":"hand"}],"conditions":[{"fact":"source.has_keyword.draw_on_action","operator":"equals","value":true}],"scope":"field_watch"},{"effectId":"card-0414-activated-remove-self-recover-blue-event","cardIds":["0414"],"cardNameJa":"灰原哀","cardNameKo":"하이바라 아이","trigger":{"event":"character.activated_ability","timing":"after"},"steps":[{"op":"move_source_to_remove_area"},{"op":"select_cards","from":"remove_area","min":0,"max":1,"optional":true,"saveAs":"recovered_event","filter":{"allOf":[{"field":"card_type","operator":"equals","value":"event"},{"field":"color","operator":"equals","value":"blue"}]},"prompt":"리무브 에이리어에서 청색 이벤트 카드를 최대 1장 선택해 패에 추가하세요."},{"op":"move_cards","from":"recovered_event","to":"hand","when":{"fact":"vars.recovered_event.count","operator":"greater_than","value":0}}],"conditions":[],"allowRestedSource":true,"activationLabelKo":"자신을 리무브하고 청색 이벤트 회수"},{"effectId":"card-1176-cutin-remove-contacting-target-and-draw","cardIds":["1176"],"cardNameJa":"小嶋元太","cardNameKo":"코지마 겐타","trigger":{"event":"character.contact_cutin_used","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.field.count_distinct_name_level_trait.4.소년탐정단","operator":"greater_than_or_equal","value":2}],"steps":[{"op":"offer_reaction","actor":"controller","prompt":"조건을 충족했습니다. 컨택 중인 상대 캐릭터를 리무브할까요? 선택하지 않아도 카드를 1장 뽑습니다.","saveAs":"remove_contact","choices":["리무브","드로우만"],"reactionId":"card-1176-cutin-remove-or-draw"},{"op":"remove_contact_target_from_context","when":{"fact":"vars.remove_contact","operator":"equals","value":"리무브"}},{"op":"draw_cards","count":1,"destination":"hand"}]},{"effectId":"card-1177-cutin-remove-contacting-target-and-draw","cardIds":["1177"],"cardNameJa":"円谷光彦","cardNameKo":"츠부라야 미츠히코","trigger":{"event":"character.contact_cutin_used","timing":"after"},"conditions":[{"fact":"turn.is_source_controller_turn","operator":"equals","value":true},{"fact":"player.field.count_distinct_name_level_trait.4.소년탐정단","operator":"greater_than_or_equal","value":2}],"steps":[{"op":"offer_reaction","actor":"controller","prompt":"조건을 충족했습니다. 컨택 중인 상대 캐릭터를 리무브할까요? 선택하지 않아도 카드를 1장 뽑습니다.","saveAs":"remove_contact","choices":["리무브","드로우만"],"reactionId":"card-1177-cutin-remove-or-draw"},{"op":"remove_contact_target_from_context","when":{"fact":"vars.remove_contact","operator":"equals","value":"리무브"}},{"op":"draw_cards","count":1,"destination":"hand"}]}]$deckdefs$::jsonb, updated_at=now() WHERE catalog_id='main';

COMMIT;