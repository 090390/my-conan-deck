-- Room card instances carry character levels in the normalized cost field.
-- Read that field for Black Impact!'s conditional draw after the opponent's discard.

UPDATE public.private_card_effect_catalog_v1 c
SET definitions = (
  SELECT jsonb_agg(
    CASE WHEN d.value->>'effectId'='card-0722-black-impact-solution-activated-discard-opponent-draw'
      THEN jsonb_set(
        d.value,
        '{steps,4,when,fact}',
        '"vars.opponent_discard.0.card.cost"'::jsonb,
        true
      )
      ELSE d.value
    END
    ORDER BY d.ordinality
  )
  FROM jsonb_array_elements(c.definitions) WITH ORDINALITY d(value,ordinality)
),
updated_at=now()
WHERE c.catalog_id='main'
  AND EXISTS (
    SELECT 1 FROM jsonb_array_elements(c.definitions) d
    WHERE d->>'effectId'='card-0722-black-impact-solution-activated-discard-opponent-draw'
  );
