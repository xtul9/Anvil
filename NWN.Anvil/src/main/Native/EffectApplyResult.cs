namespace Anvil.Native
{
  /// <summary>
  /// What an OnApply handler of CNWSEffectListHandler tells the engine to do with the effect it was given.
  /// </summary>
  internal static class EffectApplyResult
  {
    /// <summary>
    /// The engine frees the effect. The other value, 0, stores it on the object, where an effect that never applied has nothing to remove it.
    /// </summary>
    public const int Delete = 1;
  }
}
