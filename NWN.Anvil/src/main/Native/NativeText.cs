using System;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using NWNX.NET.Native;

namespace Anvil.Native
{
  /// <summary>
  /// Null-terminated text for native calls, held in memory that nobody has to free.<br/>
  /// StringUtils.GetNullTerminatedString allocates a native copy that its caller must free, and so do the string constructors
  /// of CExoString and CResRef, which never free it. BannedSymbols.txt refuses all of them.
  /// </summary>
  internal static unsafe class NativeText
  {
    /// <summary>
    /// Encodes text for a native call that copies it. Pin the result with <c>fixed</c> for the length of the call.
    /// </summary>
    public static byte[] Encode(string text)
    {
      byte[] bytes = new byte[text.Length + 1];
      StringUtils.Encoding.GetBytes(text, bytes);
      return bytes;
    }

    /// <summary>
    /// Encodes text into an array that never moves. A pointer to it is good for as long as something holds the array.
    /// </summary>
    public static byte[] EncodePinned(string text)
    {
      byte[] bytes = GC.AllocateArray<byte>(text.Length + 1, true);
      StringUtils.Encoding.GetBytes(text, bytes);
      return bytes;
    }

    /// <summary>
    /// Gets a pointer to a <c>u8</c> literal, which the compiler null-terminates and stores in the assembly. Pass only literals.
    /// </summary>
    public static byte* Literal(ReadOnlySpan<byte> literal)
    {
      return (byte*)Unsafe.AsPointer(ref MemoryMarshal.GetReference(literal));
    }
  }
}
