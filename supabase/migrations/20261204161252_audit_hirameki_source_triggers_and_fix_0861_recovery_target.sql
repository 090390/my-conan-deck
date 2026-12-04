DO $migration$
DECLARE
  v_changed integer;
  v_catalog jsonb;
BEGIN
  SELECT definitions INTO v_catalog
  FROM public.private_card_effect_catalog_v1
  WHERE catalog_id='main'
  FOR UPDATE;

  IF v_catalog IS NULL THEN
    RAISE EXCEPTION 'Main card-effect catalog not found.';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_catalog) d WHERE d->>'effectId'='card-1134-hirameki-draw-one')
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_catalog) d WHERE d->>'effectId'='card-1173-hirameki-draw-on-opponent-evidence-removed')
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_catalog) d WHERE d->>'effectId'='card-0861-hirameki-recover-heiji') THEN
    RAISE EXCEPTION 'One or more expected Hirameki definitions are missing.';
  END IF;

  UPDATE public.private_card_effect_catalog_v1 c
  SET definitions = (
    SELECT jsonb_agg(
      CASE
        WHEN e.value->>'effectId' IN (
          'card-1134-hirameki-draw-one',
          'card-1173-hirameki-draw-on-opponent-evidence-removed'
        ) THEN
          jsonb_set(e.value,'{trigger}',(e.value->'trigger')-'scope',true)
        WHEN e.value->>'effectId'='card-0861-hirameki-recover-heiji' THEN
          jsonb_set(
            jsonb_set(
              jsonb_set(
                jsonb_set(
                  e.value,
                  '{steps,0,filter,allOf,1,value}',
                  to_jsonb('遠山和葉'::text),
                  true
                ),
                '{steps,0,prompt}',
                to_jsonb('리무브 에이리어에서 토야마 카즈하를 최대 1장 선택해 패에 추가하세요.'::text),
                true
              ),
              '{reviewNotes,sourceText}',
              to_jsonb('【ヒラメキ】自分のリムーブエリアにある〚カード名［遠山和葉］〛を1枚まで選び、手札に加える。'::text),
              true
            ),
            '{reviewNotes,rationale}',
            to_jsonb('이 카드가 증거에서 리무브되면 자신의 리무브 에이리어에 있는 카드명 [토야마 카즈하]를 1장까지 선택해 패에 추가합니다.'::text),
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
