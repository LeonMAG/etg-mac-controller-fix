// Patcher for Enter the Gungeon's Assembly-CSharp.dll.
//
// It makes two small changes:
//  1. InControl.InputManager.SetupInternal() loads ProConMod.Bootstrap.Init() through
//     reflection, so the game still starts normally if ProConMod.dll is missing.
//  2. The Nintendo Switch button icons follow the letters printed on the controller
//     (the game ships them by position, Xbox style).
//
// Usage:
//   Patcher status <Assembly-CSharp.dll>         prints original | patched | unsupported
//   Patcher patch  <original.dll> <output.dll>   writes a patched copy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using Mono.Cecil;
using Mono.Cecil.Cil;

internal static class Program
{
    const string HookTypeName = "ProConMod.Bootstrap, ProConMod";
    const string HookMethodName = "Init";

    static readonly Dictionary<string, string> GlyphSwap = new Dictionary<string, string>
    {
        { "switch_a", "switch_b" }, { "switch_b", "switch_a" },
        { "switch_x", "switch_y" }, { "switch_y", "switch_x" },
    };

    static int Main(string[] args)
    {
        try
        {
            if (args.Length == 2 && args[0] == "status") return Status(args[1]);
            if (args.Length == 3 && args[0] == "patch") return Patch(args[1], args[2]);
            Console.Error.WriteLine("usage: Patcher status <Assembly-CSharp.dll> | patch <original.dll> <output.dll>");
            return 2;
        }
        catch (Exception e)
        {
            Console.Error.WriteLine("error: " + e.Message);
            return 1;
        }
    }

    static AssemblyDefinition Load(string path)
    {
        var resolver = new DefaultAssemblyResolver();
        resolver.AddSearchDirectory(Path.GetDirectoryName(Path.GetFullPath(path)));
        return AssemblyDefinition.ReadAssembly(path, new ReaderParameters { AssemblyResolver = resolver, InMemory = true });
    }

    static MethodDefinition SetupMethod(ModuleDefinition module) =>
        module.GetType("InControl.InputManager")?.Methods.FirstOrDefault(m => m.Name == "SetupInternal");

    static MethodDefinition GlyphMethod(ModuleDefinition module) =>
        module.GetType("UIControllerButtonHelper")?.Methods.FirstOrDefault(m => m.Name == "GetControllerButtonSpriteName");

    static bool IsHooked(MethodDefinition setup) =>
        setup.Body.Instructions.Any(i => i.OpCode == OpCodes.Ldstr && (string)i.Operand == HookTypeName);

    // SetupInternal must end with "ldc.i4.1; ret": the hook goes between the two.
    static bool HasExpectedTail(MethodDefinition setup)
    {
        var ins = setup.Body.Instructions;
        return ins.Count >= 2 && ins[ins.Count - 1].OpCode == OpCodes.Ret && ins[ins.Count - 2].OpCode == OpCodes.Ldc_I4_1;
    }

    static List<Instruction> GlyphStrings(MethodDefinition glyphs) =>
        glyphs.Body.Instructions.Where(i => i.OpCode == OpCodes.Ldstr && GlyphSwap.ContainsKey((string)i.Operand)).ToList();

    static string Classify(ModuleDefinition module)
    {
        var setup = SetupMethod(module);
        var glyphs = GlyphMethod(module);
        if (setup == null || glyphs == null || !setup.HasBody || !glyphs.HasBody) return "unsupported";
        if (IsHooked(setup)) return "patched";
        if (!HasExpectedTail(setup) || GlyphStrings(glyphs).Count != 4) return "unsupported";
        return "original";
    }

    static int Status(string path)
    {
        using (var asm = Load(path))
            Console.WriteLine(Classify(asm.MainModule));
        return 0;
    }

    static int Patch(string input, string output)
    {
        using (var asm = Load(input))
        {
            var module = asm.MainModule;
            var state = Classify(module);
            if (state != "original")
                throw new InvalidOperationException($"{input} is {state}; expected an unmodified Assembly-CSharp.dll");

            AddHook(module, SetupMethod(module));
            foreach (var i in GlyphStrings(GlyphMethod(module)))
                i.Operand = GlyphSwap[(string)i.Operand];

            asm.Write(output);
        }
        Console.WriteLine("patched " + output);
        return 0;
    }

    // Inserts, before the final "ret" of SetupInternal:
    //   Type t = Type.GetType("ProConMod.Bootstrap, ProConMod");
    //   if (t != null) t.GetMethod("Init").Invoke(null, null);
    static void AddHook(ModuleDefinition module, MethodDefinition setup)
    {
        // Import from the game's own mscorlib, never from the runtime this tool runs on.
        var corlib = module.TypeSystem.Object.Resolve().Module;
        var typeType = corlib.GetType("System.Type");
        var methodBaseType = corlib.GetType("System.Reflection.MethodBase");
        var getType = module.ImportReference(typeType.Methods.First(m =>
            m.Name == "GetType" && m.IsStatic && m.Parameters.Count == 1 && m.Parameters[0].ParameterType.FullName == "System.String"));
        var getMethod = module.ImportReference(typeType.Methods.First(m =>
            m.Name == "GetMethod" && !m.IsStatic && m.Parameters.Count == 1 && m.Parameters[0].ParameterType.FullName == "System.String"));
        var invoke = module.ImportReference(methodBaseType.Methods.First(m =>
            m.Name == "Invoke" && m.Parameters.Count == 2 && m.Parameters[1].ParameterType.FullName == "System.Object[]"));

        var il = setup.Body.GetILProcessor();
        var ret = setup.Body.Instructions.Last();
        var popAndSkip = il.Create(OpCodes.Pop);
        var code = new[]
        {
            il.Create(OpCodes.Ldstr, HookTypeName),
            il.Create(OpCodes.Call, getType),
            il.Create(OpCodes.Dup),
            il.Create(OpCodes.Brfalse, popAndSkip),
            il.Create(OpCodes.Ldstr, HookMethodName),
            il.Create(OpCodes.Callvirt, getMethod),
            il.Create(OpCodes.Ldnull),
            il.Create(OpCodes.Ldnull),
            il.Create(OpCodes.Callvirt, invoke),
            il.Create(OpCodes.Pop),
            il.Create(OpCodes.Br, ret),
            popAndSkip,
        };
        foreach (var instruction in code) il.InsertBefore(ret, instruction);
        setup.Body.MaxStackSize = Math.Max(setup.Body.MaxStackSize, 4);
    }
}
