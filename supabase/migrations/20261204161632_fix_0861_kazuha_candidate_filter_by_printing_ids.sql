DO $migration$
DECLARE
  v_changed integer;
  v_catalog jsonb;
  v_expected_keys text[] := ARRAY['B01027','B01033','B01033P','B02023','B02025','B02025P','B03029','B03029P','B03033','B03033P','B04016','B04016P','B04018','B04018P','B05035','B06040','B06040P','B07019','B08020','B08020P','B09022','B09022P','B10022','B10022P','D02005','D02006','D06006','D06007','PR034','PR036','PR082','PR088','PR098','PR104','PR168','PR220','PR238','PR244','PR249','PR327','PR333']::text[];
BEGIN
  SELECT definitions INTO v_catalog
  FROM public.private_card_effect_catalog_v1
  WHERE catalog_id='main'
  FOR UPDATE;

  IF v_catalog IS NULL OR NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_catalog) d
    WHERE d->>'effectId'='card-0861-hirameki-recover-heiji'
  ) THEN
    RAISE EXCEPTION 'ID 0861 Hirameki definition is missing.';
  END IF;

  UPDATE public.private_card_effect_catalog_v1 c
  SET definitions = (
    SELECT jsonb_agg(
      CASE
        WHEN e.value->>'effectId'='card-0861-hirameki-recover-heiji' THEN
          jsonb_set(
            e.value,
            '{steps,0,filter}',
            jsonb_build_object(
              'field','card_id',
              'operator','in',
              'value',to_jsonb(v_expected_keys)
            ),
            true
          )
        ELSE e.value
      END
      ORDER BY e.ordinality
    )
    FROM jsonb_array_elements(coalesce(c.definitions,'[]'::jsonb))
      WITH ORDINALITY e(value,ordinality)
  ),
  updated_at=now()
  WHERE c.catalog_id='main';

  GET DIAGNOSTICS v_changed=ROW_COUNT;
  IF v_changed<>1 THEN
    RAISE EXCEPTION 'Expected to update one main catalog row, changed %.',v_changed;
  END IF;
END
$migration$;
