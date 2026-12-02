-- The field-entry candidate payload contains the AI's private hand and must remain server-only.
REVOKE ALL ON FUNCTION public.get_private_ai_field_entry_effect_candidates_v1(uuid,uuid) FROM PUBLIC, authenticated;
GRANT EXECUTE ON FUNCTION public.get_private_ai_field_entry_effect_candidates_v1(uuid,uuid) TO service_role;
