
-- Map Black Impact! (B06105P / internal ID 0722) to its active solution ability.
DO $fix$
DECLARE v_def text; v_anchor text; v_replacement text;
BEGIN
  v_def := pg_get_functiondef('public.perform_private_turn_action_v2(uuid,text,jsonb)'::regprocedure);
  IF strpos(v_def,'card-0722-black-impact-solution-activated-discard-opponent-draw')=0 THEN
    v_anchor := $anchor$ ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
     v_case_internal_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
     v_case_effect_id:='card-1120-antique-tray-case-effect';
   ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_new_board.event_rule_code,'')='police_academy_1164' THEN$anchor$;
    v_replacement := $replace$ ELSIF v_case_key IN ('B10061P','B10061','1120') THEN
     v_case_internal_id:='1120'; v_case_name:='골동품 쟁반은 숨길 수 없다';
     v_case_effect_id:='card-1120-antique-tray-case-effect';
   ELSIF v_case_key IN ('B06105P','B06105','0722') THEN
     v_case_internal_id:='0722'; v_case_name:='블랙 임팩트!';
     v_case_effect_id:='card-0722-black-impact-solution-activated-discard-opponent-draw';
   ELSIF v_case_key IN ('PR320','PR320P','1164') OR coalesce(v_new_board.event_rule_code,'')='police_academy_1164' THEN$replace$;
    IF strpos(v_def,v_anchor)=0 THEN RAISE EXCEPTION 'Black Impact activation mapping anchor not found'; END IF;
    EXECUTE replace(v_def,v_anchor,v_replacement);
  END IF;
END
$fix$;
