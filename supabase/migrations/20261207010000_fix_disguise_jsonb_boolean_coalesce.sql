BEGIN;

-- JSONB extraction (->) must use a JSONB fallback, not a SQL boolean.
-- This branch runs when either contact participant uses a disguise.
DO $fix_disguise_jsonb_default$
DECLARE
  v_definition text;
  v_old text := $old$'dsl_original_abilities_disabled',coalesce(v_target->'dsl_original_abilities_disabled',false),$old$;
  v_new text := $new$'dsl_original_abilities_disabled',coalesce(v_target->'dsl_original_abilities_disabled','false'::jsonb),$new$;
BEGIN
  SELECT pg_get_functiondef(
    'public.perform_private_turn_action_v2_legacy(uuid,text,jsonb)'::regprocedure
  ) INTO v_definition;

  v_definition := replace(v_definition, chr(13), '');

  IF position(v_new IN v_definition) = 0 THEN
    IF position(v_old IN v_definition) = 0 THEN
      RAISE EXCEPTION 'Disguise JSONB default patch anchor not found in perform_private_turn_action_v2_legacy';
    END IF;
    v_definition := replace(v_definition, v_old, v_new);
  END IF;

  EXECUTE v_definition;
END
$fix_disguise_jsonb_default$;

COMMIT;
