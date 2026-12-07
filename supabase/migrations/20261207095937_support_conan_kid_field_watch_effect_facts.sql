BEGIN;

DO $patch_conan_kid_field_watch_facts$
DECLARE
  v_definition text;
  v_old_event text := $old$
 IF p_fact='turn.is_source_controller_turn' THEN
   RETURN to_jsonb(CASE WHEN p_context ? 'turn_ended_user_id'
     THEN p_context->>'turn_ended_user_id'=p_source_user::text
     ELSE v_match.current_turn_user_id=p_source_user END);
 END IF;
$old$;
  v_new_event text := $new$
 IF p_fact='player.event.has_detective_vs_kid_trait' THEN
   SELECT EXISTS(
     SELECT 1
     FROM public.room_player_turn_boards b
     WHERE b.room_id=p_room_id
       AND b.user_id=p_actor
       AND (
         upper(regexp_replace(coalesce(b.event_key,''),'[^A-Za-z0-9]','','g'))
           IN ('B11098','B11098P','1261','CONANVSKID1261')
         OR lower(coalesce(b.event_rule_code,''))='conan_vs_kid_1261'
       )
   ) INTO v_bool;
   RETURN to_jsonb(coalesce(v_bool,false));
 END IF;
 IF p_fact='turn.is_source_controller_turn' THEN
   RETURN to_jsonb(CASE WHEN p_context ? 'turn_ended_user_id'
     THEN p_context->>'turn_ended_user_id'=p_source_user::text
     ELSE v_match.current_turn_user_id=p_source_user END);
 END IF;
$new$;
  v_old_card_id text := $old$
 IF p_fact='entry.source.card_type' THEN RETURN coalesce(p_context#>'{entry,source,card_type}',p_context#>'{entry,source,type}','null'::jsonb); END IF;
$old$;
  v_new_card_id text := $new$
 IF p_fact='entry.source.card_id' THEN
   RETURN coalesce(
     p_context#>'{entry,source,internal_card_id}',
     p_context#>'{entry,source,internalCardId}',
     p_context#>'{entry,source,card_id}',
     p_context#>'{entry,source,cardId}',
     p_context#>'{entry,source,id_code}',
     p_context#>'{entry,source,idCode}',
     'null'::jsonb
   );
 END IF;
 IF p_fact='entry.source.card_type' THEN RETURN coalesce(p_context#>'{entry,source,card_type}',p_context#>'{entry,source,type}','null'::jsonb); END IF;
$new$;
BEGIN
  SELECT pg_get_functiondef(
    'public.private_card_effect_fact_v1(uuid,uuid,uuid,jsonb,jsonb,jsonb,text)'::regprocedure
  ) INTO v_definition;
  v_definition := replace(v_definition, chr(13), '');

  IF position(v_new_event IN v_definition)=0 THEN
    IF position(v_old_event IN v_definition)=0 THEN
      RAISE EXCEPTION 'Could not find turn fact insertion point';
    END IF;
    v_definition := replace(v_definition, v_old_event, v_new_event);
  END IF;

  IF position(v_new_card_id IN v_definition)=0 THEN
    IF position(v_old_card_id IN v_definition)=0 THEN
      RAISE EXCEPTION 'Could not find entry card ID fact insertion point';
    END IF;
    v_definition := replace(v_definition, v_old_card_id, v_new_card_id);
  END IF;

  EXECUTE v_definition;
END
$patch_conan_kid_field_watch_facts$;

COMMIT;
