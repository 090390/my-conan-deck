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
 IF p_fact LIKE 'player.hand.count_trait.%' THEN
   v_trait:=substr(p_fact,length('player.hand.count_trait.')+1);
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) h(value)
   WHERE public.private_card_effect_has_trait_v1(h.value,v_trait);
   RETURN to_jsonb(coalesce(v_count,0));
 END IF;
 IF p_fact='player.field.character.count' THEN
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
   WHERE public.private_card_effect_is_character_v1(e.value);
   RETURN to_jsonb(v_count);
 END IF;
 IF p_fact='opponent.hand.count' THEN RETURN to_jsonb(jsonb_array_length(coalesce(v_other_game.hand,'[]'::jsonb))); END IF;
 IF p_fact='player.deck.count' THEN RETURN to_jsonb(jsonb_array_length(coalesce(v_game.deck_order,'[]'::jsonb))); END IF;
 IF p_fact='player.partner.color' THEN RETURN to_jsonb(public.private_card_effect_partner_color_v1(p_room_id,p_actor)); END IF;
 IF p_fact='turn.is_source_controller_turn' THEN
   RETURN to_jsonb(CASE WHEN p_context ? 'turn_ended_user_id'
     THEN p_context->>'turn_ended_user_id'=p_source_user::text
     ELSE v_match.current_turn_user_id=p_source_user END);
 END IF;
 IF p_fact='turn.is_opponent_turn' THEN
   RETURN to_jsonb(CASE WHEN p_context ? 'turn_ended_user_id'
     THEN p_context->>'turn_ended_user_id' IS DISTINCT FROM p_source_user::text
     ELSE v_match.current_turn_user_id IS DISTINCT FROM p_source_user END);
 END IF;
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

 IF p_fact='event.removed_by_controller' THEN
   RETURN to_jsonb(coalesce(p_context->>'removed_by_user_id','')=coalesce(p_source_user::text,''));
 END IF;
 IF p_fact='entry.source.has_black_organization_trait' THEN
   RETURN to_jsonb(
     public.private_card_effect_has_trait_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb),'黒ずくめの組織')
     OR public.private_card_effect_has_trait_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb),'검은 조직')
   );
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
 END IF;
 IF p_fact='entry.source.card_name' THEN
   RETURN to_jsonb(public.private_card_effect_name_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb)));
 END IF;
 IF p_fact='entry.source.instance_id' THEN
   RETURN coalesce(p_context#>'{entry,source,instance_id}','null'::jsonb);
 END IF;
 IF p_fact='entry.source.is_watched_card' THEN
   RETURN to_jsonb(
     coalesce(p_context#>>'{entry,source,instance_id}','')
       = coalesce(p_source_card->>'instance_id','')
   );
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
 IF p_fact='contact.target.level' THEN
   v_cards:=public.private_card_effect_get_card_v1(
     p_room_id,
     nullif(p_context#>>'{contact,target_user_id}','')::uuid,
     coalesce(p_context#>>'{contact,target_instance_id}',p_context#>>'{contact,target_id}','')
   );
   IF v_cards IS NULL THEN RETURN 'null'::jsonb; END IF;
   RETURN to_jsonb(public.private_card_effect_level_v1(v_cards));
 END IF;
 IF p_fact='contact.character_instance_ids' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x.instance_id)),'[]'::jsonb) INTO v_result
   FROM (
     SELECT DISTINCT nullif(coalesce(
       p_context#>>'{contact,attacker_instance_id}',
       p_context#>>'{contact,attacker_id}',''
     ),'') AS instance_id
     UNION
     SELECT DISTINCT nullif(coalesce(
       p_context#>>'{contact,target_instance_id}',
       p_context#>>'{contact,target_id}',''
     ),'')
   ) x
   WHERE x.instance_id IS NOT NULL;
   RETURN coalesce(v_result,'[]'::jsonb);
 END IF;
 IF p_fact IN ('contact.has_level_ge_8','contact.has_level_le_7') THEN
   SELECT EXISTS(
     SELECT 1
     FROM (VALUES
       (nullif(p_context#>>'{contact,attacker_user_id}','')::uuid,
        coalesce(p_context#>>'{contact,attacker_instance_id}',p_context#>>'{contact,attacker_id}','')),
       (nullif(p_context#>>'{contact,target_user_id}','')::uuid,
        coalesce(p_context#>>'{contact,target_instance_id}',p_context#>>'{contact,target_id}',''))
     ) r(owner_id,instance_id)
     CROSS JOIN LATERAL (
       SELECT public.private_card_effect_get_card_v1(p_room_id,r.owner_id,r.instance_id) AS card
     ) c
     WHERE r.owner_id IS NOT NULL AND nullif(r.instance_id,'') IS NOT NULL
       AND c.card IS NOT NULL
       AND public.private_card_effect_is_character_v1(c.card)
       AND CASE WHEN p_fact='contact.has_level_ge_8'
         THEN public.private_card_effect_level_v1(c.card)>=8
         ELSE public.private_card_effect_level_v1(c.card)<=7 END
   ) INTO v_bool;
   RETURN to_jsonb(coalesce(v_bool,false));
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
 IF p_fact LIKE 'player.field.count_matching_trait.%' THEN
   v_trait:=substr(p_fact,length('player.field.count_matching_trait.')+1);
   v_cards:=coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb));
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(v_cards,'[]'::jsonb)) e(value)
   WHERE public.private_card_effect_is_character_v1(e.value)
     AND public.private_card_effect_has_trait_v1(e.value,v_trait);
   RETURN to_jsonb(coalesce(v_count,0));
 END IF;
 IF p_fact LIKE 'player.field.count_trait.%' THEN
   v_trait:=substr(p_fact,length('player.field.count_trait.')+1);
   v_cards:=coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb));
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(v_cards,'[]'::jsonb)) e(value)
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
$function$;

CREATE OR REPLACE FUNCTION public.private_card_effect_condition_matches_v1(p_room_id uuid, p_actor uuid, p_source_user uuid, p_source_card jsonb, p_context jsonb, p_vars jsonb, p_condition jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
 v_fact text:=p_condition->>'fact'; v_op text:=p_condition->>'operator';
 v_actual jsonb; v_expected jsonb; v_bool boolean; v_part jsonb;
 v_board public.room_player_turn_boards%rowtype; v_game public.room_player_game_states%rowtype;
 v_count integer; v_trait text; v_typ text; v_card jsonb;
BEGIN
 IF p_condition ? 'allOf' THEN
   FOR v_part IN SELECT value FROM jsonb_array_elements(coalesce(p_condition->'allOf','[]'::jsonb)) LOOP
     IF NOT public.private_card_effect_condition_matches_v1(p_room_id,p_actor,p_source_user,p_source_card,p_context,p_vars,v_part) THEN
       RETURN false;
     END IF;
   END LOOP;
   RETURN true;
 END IF;
 IF p_condition ? 'anyOf' THEN
   FOR v_part IN SELECT value FROM jsonb_array_elements(coalesce(p_condition->'anyOf','[]'::jsonb)) LOOP
     IF public.private_card_effect_condition_matches_v1(p_room_id,p_actor,p_source_user,p_source_card,p_context,p_vars,v_part) THEN
       RETURN true;
     END IF;
   END LOOP;
   RETURN false;
 END IF;
 IF p_condition ? 'not' THEN
   RETURN NOT public.private_card_effect_condition_matches_v1(p_room_id,p_actor,p_source_user,p_source_card,p_context,p_vars,p_condition->'not');
 END IF;
 IF p_condition IS NULL OR jsonb_typeof(p_condition)<>'object' THEN RETURN false; END IF;
 v_expected:=p_condition->'value';
 IF jsonb_typeof(v_expected)='object' AND v_expected ? 'fact' THEN
   v_expected:=public.private_card_effect_fact_v1(p_room_id,p_actor,p_source_user,p_source_card,p_context,p_vars,v_expected->>'fact');
 END IF;

 IF v_fact='player.field.has_original_abilityless_character' THEN
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   SELECT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb))) e(value)
     WHERE public.private_card_effect_is_character_v1(e.value) AND NOT public.private_card_effect_has_original_ability_v1(e.value)) INTO v_bool;
   v_actual:=to_jsonb(coalesce(v_bool,false));
 ELSIF v_fact='entry.source.has_original_abilityless_character' THEN
   v_actual:=to_jsonb(NOT public.private_card_effect_has_original_ability_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb)));
 ELSIF v_fact='player.field.count_level_7' THEN
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   SELECT count(*)::integer INTO v_count FROM jsonb_array_elements(coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb))) e(value)
     WHERE public.private_card_effect_is_character_v1(e.value) AND public.private_card_effect_effective_level_for_rules_v1(p_room_id,p_actor,e.value)=7;
   v_actual:=to_jsonb(coalesce(v_count,0));
 ELSIF v_fact='player.field.count_level_7_active_or_rested' THEN
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   SELECT count(*)::integer INTO v_count FROM jsonb_array_elements(coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb))) e(value)
     WHERE public.private_card_effect_is_character_v1(e.value) AND public.private_card_effect_effective_level_for_rules_v1(p_room_id,p_actor,e.value)=7
       AND NOT (coalesce((e.value->>'stunned')::boolean,false) OR coalesce((e.value->>'stun')::boolean,false)
         OR coalesce((e.value->>'is_stunned')::boolean,false) OR lower(coalesce(e.value->>'status','')) IN ('stunned','stun','スタン','ス��','스턴'));
   v_actual:=to_jsonb(coalesce(v_count,0));
 ELSIF v_fact='player.field.count_level_7_active' THEN
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   SELECT count(*)::integer INTO v_count FROM jsonb_array_elements(coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb))) e(value)
     WHERE public.private_card_effect_is_character_v1(e.value) AND public.private_card_effect_effective_level_for_rules_v1(p_room_id,p_actor,e.value)=7
       AND public.private_card_effect_is_active_v1(e.value);
   v_actual:=to_jsonb(coalesce(v_count,0));
 ELSIF v_fact='player.field.has_stunned_character' THEN
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   SELECT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb))) e(value)
     WHERE public.private_card_effect_is_character_v1(e.value)
       AND (coalesce((e.value->>'stunned')::boolean,false) OR coalesce((e.value->>'stun')::boolean,false)
         OR coalesce((e.value->>'is_stunned')::boolean,false) OR lower(coalesce(e.value->>'status','')) IN ('stunned','stun','スタン','ス��','스턴'))) INTO v_bool;
   v_actual:=to_jsonb(coalesce(v_bool,false));
 ELSIF v_fact='vars.selected.is_miyano_search_exempt' THEN
   v_card:=coalesce(p_vars#>'{selected,0,card}',p_vars#>'{selected,0}','{}'::jsonb);
   v_bool:=public.private_card_effect_name_matches_v1(v_card,'諸星大')
     OR public.private_card_effect_name_matches_v1(v_card,'宮野志保')
     OR public.private_card_effect_name_matches_v1(v_card,'宮野エレーナ')
     OR public.private_card_effect_name_matches_v1(v_card,'宮野厚司');
   v_actual:=to_jsonb(coalesce(v_bool,false));
 ELSIF v_fact='player.field.has_card_id' THEN
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   SELECT EXISTS(
     SELECT 1 FROM jsonb_array_elements(coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb))) e(value)
     WHERE public.private_card_effect_matches_id_v1(e.value,jsonb_build_array(trim(both '"' from v_expected::text)))
   ) INTO v_bool;
   v_actual:=to_jsonb(coalesce(v_bool,false));
 ELSIF v_fact='entry.source.card_name' AND v_op='name_matches' THEN
   RETURN public.private_card_effect_name_matches_v1(
     coalesce(p_context#>'{entry,source}','{}'::jsonb),trim(both '"' from v_expected::text)
   );
 ELSIF v_fact='player.field.has_card_name' THEN
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   SELECT EXISTS(
     SELECT 1 FROM jsonb_array_elements(coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb))) e(value)
     WHERE public.private_card_effect_name_matches_v1(e.value,trim(both '"' from v_expected::text))
   ) INTO v_bool;
   IF NOT coalesce(v_bool,false) THEN
     SELECT EXISTS(
       SELECT 1
       FROM jsonb_array_elements(coalesce(p_source_card->'dsl_bond_name_overrides','[]'::jsonb)) x(value)
       WHERE (coalesce((x.value->>'anyName')::boolean,false)
              OR lower(coalesce(x.value->>'name',''))=lower(trim(both '"' from v_expected::text)))
         AND coalesce(nullif(x.value->>'expires_turn_number','')::integer,-1)=
             (SELECT turn_number FROM public.room_match_states WHERE room_id=p_room_id)
     ) INTO v_bool;
   END IF;
   IF v_op='name_matches' THEN RETURN coalesce(v_bool,false); END IF;
   -- Backward compatibility: existing catalog definitions use equals + a card-name string.
   IF jsonb_typeof(v_expected)<>'boolean' THEN RETURN coalesce(v_bool,false); END IF;
   v_actual:=to_jsonb(v_bool);

 ELSIF v_fact='player.hand.count_matching_trait' THEN
   SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=p_actor;
   v_trait:=coalesce(p_condition->>'trait','');
   v_typ:=coalesce(p_condition->>'cardType','character');
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(v_game.hand,'[]'::jsonb)) e(value)
   WHERE (v_typ<>'character' OR public.private_card_effect_is_character_v1(e.value))
     AND public.private_card_effect_has_trait_v1(e.value,v_trait)
     AND (nullif(p_condition->>'levelMax','') IS NULL
          OR public.private_card_effect_level_v1(e.value) <= (p_condition->>'levelMax')::integer)
     AND (nullif(p_condition->>'excludeCardId','') IS NULL
          OR NOT public.private_card_effect_matches_id_v1(e.value,jsonb_build_array(p_condition->>'excludeCardId')));
   v_actual:=to_jsonb(v_count);
 ELSIF v_fact='player.field.count_matching_trait' THEN
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb))) e(value)
   WHERE public.private_card_effect_is_character_v1(e.value)
     AND public.private_card_effect_has_trait_v1(e.value,coalesce(p_condition->>'trait',''))
     AND (coalesce((p_condition->>'excludeSource')::boolean,false) IS NOT TRUE
          OR e.value->>'instance_id' IS DISTINCT FROM p_source_card->>'instance_id');
   v_actual:=to_jsonb(v_count);
 ELSIF v_fact='player.field.character_count' THEN
   SELECT * INTO v_board FROM public.room_player_turn_boards WHERE room_id=p_room_id AND user_id=p_actor;
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(p_context->'projected_field_cards',coalesce(v_board.field_cards,'[]'::jsonb))) e(value)
   WHERE public.private_card_effect_is_character_v1(e.value);
   v_actual:=to_jsonb(v_count);
 ELSIF v_fact='player.remove_area.count_matching_trait' THEN
   SELECT * INTO v_game FROM public.room_player_game_states WHERE room_id=p_room_id AND user_id=p_actor;
   v_trait:=coalesce(p_condition->>'trait','');
   v_typ:=coalesce(p_condition->>'cardType','character');
   SELECT count(*)::integer INTO v_count
   FROM jsonb_array_elements(coalesce(v_game.remove_cards,'[]'::jsonb)) e(value)
   WHERE (v_typ<>'character' OR public.private_card_effect_is_character_v1(e.value))
     AND public.private_card_effect_has_trait_v1(e.value,v_trait);
   v_actual:=to_jsonb(v_count);
 ELSIF v_fact='opponent.field.has_conan_vs_kid_eligible_return_target' THEN
   SELECT EXISTS(
     SELECT 1
     FROM public.room_players rp
     JOIN public.room_player_turn_boards ob
       ON ob.room_id=rp.room_id AND ob.user_id=rp.user_id
     CROSS JOIN LATERAL jsonb_array_elements(coalesce(ob.field_cards,'[]'::jsonb)) e(value)
     WHERE rp.room_id=p_room_id
       AND rp.user_id<>p_actor
       AND public.private_card_effect_is_character_v1(e.value)
       AND (
         coalesce(e.value->>'status',
           CASE WHEN coalesce((e.value->>'rested')::boolean,false) THEN 'rested' ELSE 'active' END)='rested'
         OR coalesce((e.value->>'rested')::boolean,false)
       )
       AND public.private_card_effect_level_v1(e.value)<=7
       AND upper(coalesce(e.value->>'rarity',e.value->>'rarity_code','')) NOT IN ('MR','MRP')
   ) INTO v_bool;
   v_actual:=to_jsonb(coalesce(v_bool,false));
 ELSE
   v_actual:=public.private_card_effect_fact_v1(p_room_id,p_actor,p_source_user,p_source_card,p_context,p_vars,v_fact);
 END IF;

 IF v_actual IS NULL OR v_actual='null'::jsonb THEN
   IF v_op='equals' THEN RETURN v_expected='null'::jsonb; END IF;
   RETURN false;
 END IF;
 CASE v_op
  WHEN 'equals' THEN RETURN v_actual=v_expected;
  WHEN 'not_equals' THEN RETURN v_actual IS DISTINCT FROM v_expected;
  WHEN 'name_matches' THEN RETURN false;
  WHEN 'in' THEN RETURN EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(v_expected,'[]'::jsonb)) e(value) WHERE e.value=v_actual);
  WHEN 'less_than' THEN RETURN (v_actual #>> '{}')::numeric < (v_expected #>> '{}')::numeric;
  WHEN 'less_than_or_equal' THEN RETURN (v_actual #>> '{}')::numeric <= (v_expected #>> '{}')::numeric;
  WHEN 'greater_than' THEN RETURN (v_actual #>> '{}')::numeric > (v_expected #>> '{}')::numeric;
  WHEN 'greater_than_or_equal' THEN RETURN (v_actual #>> '{}')::numeric >= (v_expected #>> '{}')::numeric;
  ELSE RETURN false;
 END CASE;
EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range THEN
 RETURN false;
END
$function$;

CREATE OR REPLACE FUNCTION public.get_private_ai_field_entry_effect_candidates_v1(p_room_id uuid, p_ai_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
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
  v_projected_field jsonb;
  v_watch_card jsonb;
  v_watch_definition jsonb;
  v_watch_used jsonb;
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
      v_projected_field:=coalesce(v_board.field_cards,'[]'::jsonb)||jsonb_build_array(v_card);
      v_context:=jsonb_build_object(
        'entry',jsonb_build_object(
          'method',v_method,
          'is_first_character_this_turn',v_board.first_character_entered_this_turn IS NULL,
          'source',v_card,
          'controller_user_id',p_ai_user_id::text
        ),
        'turn_number',v_match.turn_number,
        'projected_field_cards',v_projected_field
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

      FOR v_watch_card IN
        SELECT e.value
        FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
        WHERE NOT coalesce((e.value->>'dsl_original_abilities_disabled')::boolean,false)
      LOOP
        FOR v_watch_definition IN
          SELECT d.value
          FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb)) d(value)
          WHERE d.value->'trigger'->>'event'='character.entered_field'
            AND d.value->'trigger'->>'scope'='field_watch'
            AND NOT coalesce((d.value->>'continuous')::boolean,false)
            AND public.private_card_effect_matches_id_v1(v_watch_card,coalesce(d.value->'cardIds','[]'::jsonb))
        LOOP
          IF public.private_card_effect_conditions_match_v1(
            p_room_id,p_ai_user_id,p_ai_user_id,v_watch_card,v_context,'{}'::jsonb,
            coalesce(v_watch_definition->'conditions','[]'::jsonb)
          ) THEN
            v_candidates:=v_candidates||jsonb_build_array(jsonb_build_object(
              'source_instance_id',v_card->>'instance_id',
              'effect_source_instance_id',v_watch_card->>'instance_id',
              'effect_source_card',v_watch_card,
              'candidate_kind','field_watch',
              'effect_id',v_watch_definition->>'effectId',
              'entry_method',v_method,
              'definition',v_watch_definition
            ));
          END IF;
        END LOOP;
      END LOOP;

      FOR v_watch_card IN
        SELECT e.value
        FROM jsonb_array_elements(coalesce(v_board.field_cards,'[]'::jsonb)) e(value)
        WHERE public.private_card_effect_is_active_v1(e.value)
          AND NOT coalesce((e.value->>'dsl_original_abilities_disabled')::boolean,false)
      LOOP
        FOR v_watch_definition IN
          SELECT d.value
          FROM jsonb_array_elements(coalesce(v_catalog,'[]'::jsonb)) d(value)
          WHERE d.value->'trigger'->>'event'='character.activated_ability'
            AND NOT coalesce((d.value->>'continuous')::boolean,false)
            AND v_match.current_turn_user_id=p_ai_user_id
            AND public.private_card_effect_matches_id_v1(v_watch_card,coalesce(d.value->'cardIds','[]'::jsonb))
        LOOP
          IF coalesce((v_watch_definition->>'oncePerTurn')::boolean,false) THEN
            v_watch_used:=coalesce(v_watch_card->'dsl_effect_uses','[]'::jsonb);
            IF EXISTS(
              SELECT 1 FROM jsonb_array_elements(v_watch_used) u(value)
              WHERE u.value->>'effect_id'=v_watch_definition->>'effectId'
                AND coalesce(nullif(u.value->>'turn_number','')::integer,-1)=v_match.turn_number
            ) THEN CONTINUE; END IF;
          END IF;
          IF public.private_card_effect_conditions_match_v1(
            p_room_id,p_ai_user_id,p_ai_user_id,v_watch_card,v_context,'{}'::jsonb,
            coalesce(v_watch_definition->'conditions','[]'::jsonb)
          ) THEN
            v_candidates:=v_candidates||jsonb_build_array(jsonb_build_object(
              'source_instance_id',v_card->>'instance_id',
              'effect_source_instance_id',v_watch_card->>'instance_id',
              'effect_source_card',v_watch_card,
              'candidate_kind','unlocked_activation',
              'effect_id',v_watch_definition->>'effectId',
              'entry_method',v_method,
              'definition',v_watch_definition
            ));
          END IF;
        END LOOP;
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
 SELECT CASE
   WHEN p_trigger_event='player.turn_ended'
        AND nullif(p_context->>'turn_number','') IS NOT NULL
     THEN (p_context->>'turn_number')::integer
   ELSE turn_number
 END INTO v_turn
 FROM public.room_match_states WHERE room_id=p_room_id;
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
   v_scope:=coalesce(v_def->'trigger'->>'scope','source');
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
$function$;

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
 v_min_select integer; v_max_select integer; v_removed boolean:=false;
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
     SELECT public.private_card_effect_move_event_to_remove_v1(
       p_room_id,v_run.source_user_id,v_run.source_instance_id
     ) INTO v_removed;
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

     IF coalesce(v_removed,false) THEN
       v_effect_source_card:=coalesce(v_effect_context->'source_card','{}'::jsonb);
       PERFORM public.private_card_effect_start_event_v1(
         p_room_id,v_run.source_user_id,v_run.source_user_id,v_effect_source_card,'event.resolved',
         jsonb_build_object(
           'entry',jsonb_build_object(
             'method',coalesce(v_effect_context#>>'{entry,method}','event_resolved'),
             'source',v_effect_source_card,
             'controller_user_id',v_run.source_user_id::text
           ),
           'turn_number',(SELECT turn_number FROM public.room_match_states WHERE room_id=p_room_id),
           'resume_pending',v_effect_context->'resume_pending'
         ),NULL,false
       );
       IF EXISTS(SELECT 1 FROM public.private_card_effect_runs_v1 WHERE room_id=p_room_id) THEN
         RETURN;
       END IF;
     END IF;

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
     SELECT * INTO v_game FROM public.room_player_game_states
       WHERE room_id=p_room_id AND user_id=v_owner FOR UPDATE;
     v_selected_ids:='{}'::text[];
     IF lower(coalesce(v_step->>'from',''))='top_facedown_evidence' THEN
       SELECT coalesce(array_agg(x.value->>'instance_id' ORDER BY x.ordinality DESC),'{}'::text[])
         INTO v_selected_ids
       FROM (
         SELECT e.value,e.ordinality
         FROM jsonb_array_elements(coalesce(v_game.evidence_cards,'[]'::jsonb))
           WITH ORDINALITY e(value,ordinality)
         WHERE NOT coalesce(nullif(e.value->>'face_up','')::boolean,false)
           AND nullif(e.value->>'instance_id','') IS NOT NULL
         ORDER BY e.ordinality DESC
         LIMIT greatest(0,coalesce(nullif(v_step->>'count','')::integer,1))
       ) x;
     ELSE
       v_path:=string_to_array(replace(coalesce(v_step->>'from',''),'vars.',''),'.');
       v_data:=v_vars #> v_path;
       FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_data,'[]'::jsonb)) LOOP
         v_card:=coalesce(v_item->'card',v_item);
         IF nullif(v_card->>'instance_id','') IS NOT NULL THEN
           v_selected_ids:=array_append(v_selected_ids,v_card->>'instance_id');
         END IF;
       END LOOP;
     END IF;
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
     v_from:=coalesce(v_step->>'from','');
     -- Built-in source_character means the effect's own field card. Resolve it
     -- directly just as grant_keyword/modify_stat do; it is not a vars.* path.
     IF replace(v_from,'vars.','')='source_character' THEN
       v_current:=public.private_card_effect_get_card_v1(
         p_room_id,v_source_user,v_effect_source_instance_id
       );
       IF v_current IS NULL THEN
         RAISE EXCEPTION '이동할 효과 발동 캐릭터를 현장에서 찾지 못했습니다.';
       END IF;
       v_data:=jsonb_build_array(jsonb_build_object(
         'owner_user_id',v_source_user,
         'zone','field',
         'instance_id',v_effect_source_instance_id,
         'card',v_current
       ));
     ELSE
       v_path:=string_to_array(replace(v_from,'vars.',''),'.');
       v_data:=v_vars #> v_path;
     END IF;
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
           'expires_turn_number',(SELECT turn_number + CASE WHEN coalesce(v_step->>'duration','')='opponent_turn_end' THEN 1 ELSE 0 END FROM public.room_match_states WHERE room_id=p_room_id)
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

   ELSIF v_op='remove_selected_contact_character' THEN
     v_path:=string_to_array(replace(coalesce(v_step->>'target',''),'vars.',''),'.');
     v_data:=v_vars #> v_path;
     v_item:=v_data->0;
     IF v_item IS NOT NULL THEN
       v_card:=coalesce(v_item->'card',v_item);
       v_target_owner:=coalesce(nullif(v_item->>'owner_user_id','')::uuid,v_owner);
       v_contact_instance:=coalesce(v_card->>'instance_id',v_item->>'instance_id','');
       IF v_contact_instance IN (
         coalesce(v_effect_context#>>'{contact,attacker_instance_id}',v_effect_context#>>'{contact,attacker_id}',''),
         coalesce(v_effect_context#>>'{contact,target_instance_id}',v_effect_context#>>'{contact,target_id}','')
       ) THEN
         v_current:=public.private_card_effect_get_card_v1(p_room_id,v_target_owner,v_contact_instance);
         IF v_current IS NOT NULL THEN
           PERFORM public.private_card_effect_move_card_v1(
             p_room_id,v_target_owner,'field',v_current,'remove_area',v_target_owner
           );
           UPDATE public.private_card_effect_runs_v1
             SET context=jsonb_set(coalesce(context,'{}'::jsonb),'{clear_resume_pending}','true'::jsonb,true),
                 updated_at=now()
             WHERE room_id=p_room_id;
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
$function$;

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

  v_removed:=v_evidence->(v_evidence_count-1);
  SELECT coalesce(jsonb_agg(e.value ORDER BY e.ordinality),'[]'::jsonb)
    INTO v_remaining
  FROM jsonb_array_elements(v_evidence) WITH ORDINALITY e(value,ordinality)
  WHERE e.ordinality<v_evidence_count;

  UPDATE public.room_player_game_states gs
  SET evidence_cards=v_remaining,
      remove_cards=coalesce(gs.remove_cards,'[]'::jsonb)||jsonb_build_array(
        (v_removed
          - 'face_up' - 'rested' - 'status' - 'ap_bonus' - 'level_bonus'
          - 'summoned_this_turn' - 'resolving')
        || jsonb_build_object('face_up',true,'hirameki_achieved',true)
      ),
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

  PERFORM public.private_card_effect_start_event_v1(
    p_room_id,v_ai_user_id,v_ai_user_id,
    (v_removed
      - 'face_up' - 'rested' - 'status' - 'ap_bonus' - 'level_bonus'
      - 'summoned_this_turn' - 'resolving')
      || jsonb_build_object('face_up',true,'hirameki_achieved',true),
    'evidence.card_removed',
    jsonb_build_object(
      'source_area','remove_area',
      'evidence_owner_user_id',v_ai_user_id::text,
      'removed_by_user_id',v_user::text
    ),
    NULL,false
  );

  RETURN public.get_private_turn_state_v2(p_room_id);
END
$function$;


UPDATE public.private_card_effect_catalog_v1 c
SET definitions=(
  SELECT jsonb_agg(
    CASE WHEN d.value->>'effectId'='card-1139-returning-detective-case-effect'
      THEN jsonb_set(
        jsonb_set(
          d.value,
          '{steps}',
          '[
            {"op":"flip_evidence","from":"top_facedown_evidence","count":3},
            {
              "op":"select_cards",
              "max":1,"min":0,"from":"field",
              "filter":{"allOf":[
                {"field":"card_type","value":"character","operator":"equals"},
                {"field":"card_name","value":"松田陣平","operator":"name_matches"}
              ]},
              "prompt":"자신의 현장에서 마츠다 진페이를 최대 1장 선택해 앞면 증거로 얻습니다.",
              "saveAs":"matsuda","optional":true,"targetController":"self"
            },
            {
              "op":"move_cards","to":"evidence_area","from":"matsuda",
              "when":{"fact":"vars.matsuda.count","value":0,"operator":"greater_than"},
              "faceUp":true
            }
          ]'::jsonb,
          true
        ),
        '{activationLabelKo}',
        '"최근 뒷면 증거 3장 자동 공개 · 마츠다 진페이 1장 증거 획득"'::jsonb,
        true
      )
      ELSE d.value
    END ORDER BY d.ordinality
  )
  FROM jsonb_array_elements(c.definitions) WITH ORDINALITY d(value,ordinality)
)
WHERE c.catalog_id='main';
