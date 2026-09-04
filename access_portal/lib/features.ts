/**
 * Which features a company's tills may use.
 *
 * Pure, so both routes share one rule and a test can reach it: the control app
 * writes this map through /api/control/features and every till reads it back
 * through /api/sync/features. Two copies of the coercion would eventually
 * disagree, and the way they would disagree is by enabling something the owner
 * switched off.
 *
 * The till treats an absent or empty map as "nothing restricted" — see
 * `Features` in theye_pos — so this never has to invent a default, and a
 * company that has never set a switch is not a special case anywhere.
 */
export type FeatureMap = Record<string, boolean>;

/** Feature names are identifiers, not free text. */
const NAME = /^[a-z0-9_]{1,64}$/;

/**
 * Coerces whatever came out of the database or off the wire into real
 * booleans.
 *
 * The value matters more than it looks: JSON that arrived with the *string*
 * `"false"` is truthy in Dart and in TypeScript alike, so a switch the owner
 * turned off would read as on at the counter. Anything that is not exactly
 * true — or the string "true", which is what a form post produces — is false.
 */
export function cleanFeatures(raw: unknown): FeatureMap {
  const out: FeatureMap = {};
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return out;
  for (const [name, value] of Object.entries(raw as Record<string, unknown>)) {
    if (!NAME.test(name)) continue;
    out[name] = value === true || value === "true";
  }
  return out;
}
