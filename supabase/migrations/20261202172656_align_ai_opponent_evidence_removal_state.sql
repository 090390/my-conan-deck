-- Match the existing evidence-to-remove completion state without the AI approval window.
DO $patch$
DECLARE
  v_definition text;
  v_old text;
BEGIN
  SELECT pg_get_functiondef('public.remove_private_opponent_top_evidence_v1(uuid)'::regprocedure)
    INTO v_definition;

  v_old := $old$jsonb_build_array(v_removed)$old$;
  IF position(v_old in v_definition)=0 THEN
    RAISE EXCEPTION 'Could not locate the removed evidence append expression';
  END IF;

  v_definition := replace(v_definition, v_old,
    $new$jsonb_build_array(
        (v_removed
          - 'face_up' - 'rested' - 'status' - 'ap_bonus' - 'level_bonus'
          - 'summoned_this_turn' - 'resolving')
        || jsonb_build_object('face_up',true,'hirameki_achieved',true)
      )$new$);

  EXECUTE v_definition;
END
$patch$;
