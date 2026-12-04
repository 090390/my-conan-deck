
-- Accept both Japanese source-card traits and Korean localized card traits.
DO $fix$
DECLARE v_def text; v_anchor text; v_replacement text;
BEGIN
  v_def := pg_get_functiondef('public.private_card_effect_fact_v1(uuid,uuid,uuid,jsonb,jsonb,jsonb,text)'::regprocedure);
  IF strpos(v_def,'검은 조직')=0 THEN
    v_anchor := $anchor$ IF p_fact='entry.source.has_black_organization_trait' THEN
   RETURN to_jsonb(public.private_card_effect_has_trait_v1(
     coalesce(p_context#>'{entry,source}','{}'::jsonb),'黒ずくめの組織'
   ));
 END IF;$anchor$;
    v_replacement := $replace$ IF p_fact='entry.source.has_black_organization_trait' THEN
   RETURN to_jsonb(
     public.private_card_effect_has_trait_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb),'黒ずくめの組織')
     OR public.private_card_effect_has_trait_v1(coalesce(p_context#>'{entry,source}','{}'::jsonb),'검은 조직')
   );
 END IF;$replace$;
    IF strpos(v_def,v_anchor)=0 THEN RAISE EXCEPTION 'Black organization trait alias anchor not found'; END IF;
    EXECUTE replace(v_def,v_anchor,v_replacement);
  END IF;
END
$fix$;
