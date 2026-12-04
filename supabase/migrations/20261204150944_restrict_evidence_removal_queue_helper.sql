REVOKE ALL ON FUNCTION public.private_card_effect_queue_evidence_removed_triggers_v1(uuid,uuid,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.private_card_effect_queue_evidence_removed_triggers_v1(uuid,uuid,jsonb) TO service_role;
