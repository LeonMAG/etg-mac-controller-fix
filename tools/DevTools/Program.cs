// Read-only developer tools for Enter the Gungeon: look into the game's code without a
// decompiler, and decode the control bindings the game saves. Never writes anything.
//
// Usually run through scripts/devtools.sh, which finds the game and fills in <dll>.
//
//   DevTools find     <dll> <text>               types and members whose name contains <text>
//   DevTools members  <dll> <Type>...            fields (with constant values) and method signatures
//   DevTools il       <dll> <Type>[::Method]...  IL of the methods
//   DevTools refs     <dll> <text>               methods whose IL mentions <text> (member or string)
//   DevTools enum     <dll> <Type>               name = value for an enum
//   DevTools bindings <dll> <file.options>...    saved control bindings, with known problems
//
// Type names are full names; nested types use "/" or "+" (GameOptions/ControllerSymbology).
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using Mono.Cecil;
using Mono.Cecil.Cil;

internal static class Program
{
    static int Main(string[] args)
    {
        if (args.Length < 3)
        {
            Console.Error.WriteLine("usage: DevTools <find|members|il|refs|enum|bindings> <Assembly-CSharp.dll> <args...>");
            return 2;
        }
        try
        {
            var module = Load(args[1]);
            var rest = args.Skip(2).ToArray();
            switch (args[0])
            {
                case "find": return Find(module, rest[0]);
                case "members": return ForTypes(module, rest, Members);
                case "il": return Il(module, rest);
                case "refs": return Refs(module, rest[0]);
                case "enum": return ForTypes(module, rest, PrintEnum);
                case "bindings": return Bindings.Run(module, rest);
                default:
                    Console.Error.WriteLine("unknown command: " + args[0]);
                    return 2;
            }
        }
        catch (Exception e)
        {
            Console.Error.WriteLine("error: " + e.Message);
            return 1;
        }
    }

    static ModuleDefinition Load(string path)
    {
        var resolver = new DefaultAssemblyResolver();
        resolver.AddSearchDirectory(Path.GetDirectoryName(Path.GetFullPath(path)));
        return AssemblyDefinition.ReadAssembly(path, new ReaderParameters { AssemblyResolver = resolver, InMemory = true }).MainModule;
    }

    internal static TypeDefinition FindType(ModuleDefinition module, string name)
    {
        name = name.Replace('+', '/');
        return module.GetTypes().FirstOrDefault(t => t.FullName == name);
    }

    static int ForTypes(ModuleDefinition module, string[] names, Action<TypeDefinition> action)
    {
        int status = 0;
        foreach (var name in names)
        {
            var type = FindType(module, name);
            if (type == null) { Console.Error.WriteLine("type not found: " + name); status = 1; continue; }
            action(type);
        }
        return status;
    }

    static string Access(FieldDefinition f) =>
        f.IsPublic ? "public" : f.IsFamily ? "protected" : f.IsAssembly ? "internal" : f.IsFamilyOrAssembly ? "protected internal" : "private";

    static string Access(MethodDefinition m) =>
        m.IsPublic ? "public" : m.IsFamily ? "protected" : m.IsAssembly ? "internal" : m.IsFamilyOrAssembly ? "protected internal" : "private";

    static string Signature(MethodDefinition m) =>
        $"{m.ReturnType.Name} {m.Name}({string.Join(", ", m.Parameters.Select(p => p.ParameterType.Name + " " + p.Name))})";

    static void Members(TypeDefinition t)
    {
        Console.WriteLine($"{t.FullName} : {t.BaseType?.FullName ?? "-"}{(t.IsAbstract ? " (abstract)" : "")}{(t.IsPublic || t.IsNestedPublic ? "" : " (not public)")}");
        foreach (var f in t.Fields)
            Console.WriteLine($"  field  {Access(f)} {(f.IsStatic ? "static " : "")}{f.FieldType.Name} {f.Name}{(f.HasConstant ? " = " + f.Constant : "")}");
        foreach (var p in t.Properties)
            Console.WriteLine($"  prop   {p.PropertyType.Name} {p.Name} {{{(p.GetMethod != null ? " get(" + Access(p.GetMethod) + ");" : "")}{(p.SetMethod != null ? " set(" + Access(p.SetMethod) + ");" : "")} }}");
        foreach (var m in t.Methods)
            Console.WriteLine($"  method {Access(m)} {(m.IsStatic ? "static " : "")}{(m.IsAbstract ? "abstract " : m.IsVirtual ? "virtual " : "")}{Signature(m)}");
        foreach (var n in t.NestedTypes)
            Console.WriteLine($"  nested {n.FullName}");
    }

    static void PrintEnum(TypeDefinition t)
    {
        foreach (var f in t.Fields.Where(f => f.HasConstant))
            Console.WriteLine($"{f.Name} = {f.Constant}");
    }

    static int Il(ModuleDefinition module, string[] specs)
    {
        int status = 0;
        foreach (var spec in specs)
        {
            var parts = spec.Split(new[] { "::" }, StringSplitOptions.None);
            var type = FindType(module, parts[0]);
            if (type == null) { Console.Error.WriteLine("type not found: " + parts[0]); status = 1; continue; }
            var methods = type.Methods.Where(m => parts.Length < 2 || m.Name == parts[1]).ToList();
            if (methods.Count == 0) { Console.Error.WriteLine("method not found: " + spec); status = 1; }
            foreach (var m in methods)
            {
                Console.WriteLine($"=== {m.FullName}");
                if (!m.HasBody) { Console.WriteLine("  (no body)"); continue; }
                foreach (var i in m.Body.Instructions) Console.WriteLine("  " + i);
            }
        }
        return status;
    }

    static int Find(ModuleDefinition module, string text)
    {
        bool Match(string s) => s.IndexOf(text, StringComparison.OrdinalIgnoreCase) >= 0;
        foreach (var t in module.GetTypes())
        {
            if (Match(t.Name)) Console.WriteLine($"type   {t.FullName}");
            foreach (var f in t.Fields.Where(f => Match(f.Name))) Console.WriteLine($"field  {t.FullName}::{f.Name} ({f.FieldType.Name})");
            foreach (var p in t.Properties.Where(p => Match(p.Name))) Console.WriteLine($"prop   {t.FullName}::{p.Name} ({p.PropertyType.Name})");
            foreach (var m in t.Methods.Where(m => !m.IsGetter && !m.IsSetter && Match(m.Name))) Console.WriteLine($"method {t.FullName}::{Signature(m)}");
        }
        return 0;
    }

    static int Refs(ModuleDefinition module, string text)
    {
        foreach (var t in module.GetTypes())
            foreach (var m in t.Methods.Where(m => m.HasBody))
                foreach (var i in m.Body.Instructions)
                {
                    string operand = i.Operand is MemberReference r ? r.FullName : i.Operand as string;
                    if (operand != null && operand.IndexOf(text, StringComparison.Ordinal) >= 0)
                        Console.WriteLine($"{m.FullName}  {i.Offset:x4}: {i.OpCode} {operand}");
                }
        return 0;
    }
}

// Decodes InControl's binary binding format ("BIND"), which Enter the Gungeon stores as
// base64 in playerOneBindingDataV2 / playerTwoBindingDataV2 of its .options files.
//
//   "BIND" | ushort version | int actionCount
//   per action: string name (7-bit length prefix) | int bindingCount | bindings
//   per binding: int type, then
//     1 device control:          int InputControlType
//     2 keyboard (KeyCombo):     int includeCount, ulong includeKeys [v2: int excludeCount, ulong excludeKeys]
//                                (each key is one byte of the ulong, an InControl.Key value)
//     3 mouse:                   int InControl.Mouse
//     4 unknown device control:  int InputControlType (Analog0.. / Button0..), int InputRangeType
internal static class Bindings
{
    static readonly string[] Players = { "playerOneBindingDataV2", "playerTwoBindingDataV2" };
    static readonly string[] Presets = { "m_currentControlPreset", "m_currentControlPresetP2" };

    public static int Run(ModuleDefinition module, string[] files)
    {
        var controls = EnumNames(module, "InControl.InputControlType");
        var keys = EnumNames(module, "InControl.Key");
        var mouse = EnumNames(module, "InControl.Mouse");
        var ranges = EnumNames(module, "InControl.InputRangeType");
        int problems = 0;

        foreach (var file in files)
        {
            Console.WriteLine(Path.GetFileName(file));
            var text = File.ReadAllText(file);
            int start = text.IndexOf('{');
            if (start < 0) throw new InvalidDataException(file + " is not an options file");
            using var json = JsonDocument.Parse(text.Substring(start));

            for (int p = 0; p < 2; p++)
            {
                string preset = Str(json.RootElement, Presets[p]) ?? "?";
                string data = Str(json.RootElement, Players[p]);
                Console.WriteLine($"  Player {p + 1} (control preset: {preset})");
                if (string.IsNullOrEmpty(data)) { Console.WriteLine("    no saved bindings: the preset's defaults apply"); continue; }

                foreach (var (action, list) in Decode(Convert.FromBase64String(data), controls, keys, mouse, ranges))
                {
                    Console.WriteLine($"    {action,-22} {(list.Count == 0 ? "(none)" : string.Join(", ", list.Select(b => b.Text)))}");
                    if (list.Any(b => b.Unknown) && !list.Any(b => b.Device))
                    {
                        problems++;
                        Console.WriteLine($"      ! bound only to an unknown controller's {string.Join("/", list.Where(b => b.Unknown).Select(b => b.Control))}: " +
                                          "controllers the game knows (like ProConMod's) can't trigger it. Rebind it in the game's controls options.");
                    }
                }
            }
        }
        Console.WriteLine(problems == 0 ? "No problems found." : $"{problems} problem(s) found.");
        return 0;
    }

    static string Str(JsonElement root, string name) =>
        root.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

    static Dictionary<long, string> EnumNames(ModuleDefinition module, string type)
    {
        var t = Program.FindType(module, type) ?? throw new InvalidOperationException(type + " not found in the game assembly");
        var names = new Dictionary<long, string>();
        foreach (var f in t.Fields.Where(f => f.HasConstant))
        {
            long value = Convert.ToInt64(f.Constant);
            if (!names.ContainsKey(value)) names[value] = f.Name;
        }
        return names;
    }

    static string Name(Dictionary<long, string> names, long value) => names.TryGetValue(value, out var n) ? n : value.ToString();

    internal sealed class Binding
    {
        public string Text;
        public string Control;
        public bool Device;
        public bool Unknown;
    }

    static List<(string, List<Binding>)> Decode(byte[] data, Dictionary<long, string> controls, Dictionary<long, string> keys,
                                                Dictionary<long, string> mouse, Dictionary<long, string> ranges)
    {
        using var reader = new BinaryReader(new MemoryStream(data), Encoding.UTF8);
        if (Encoding.ASCII.GetString(reader.ReadBytes(4)) != "BIND") throw new InvalidDataException("binding data doesn't start with BIND");
        ushort version = reader.ReadUInt16();
        if (version < 1 || version > 2) throw new InvalidDataException("unsupported binding data version " + version);
        int count = reader.ReadInt32();
        var actions = new List<(string, List<Binding>)>();
        for (int a = 0; a < count; a++)
        {
            string name = reader.ReadString();
            int n = reader.ReadInt32();
            var list = new List<Binding>();
            for (int b = 0; b < n; b++)
            {
                int type = reader.ReadInt32();
                switch (type)
                {
                    case 1:
                    {
                        string control = Name(controls, reader.ReadInt32());
                        list.Add(new Binding { Text = "Controller " + control, Control = control, Device = true });
                        break;
                    }
                    case 2:
                    {
                        int includeCount = reader.ReadInt32();
                        ulong include = reader.ReadUInt64();
                        string combo = string.Join("+", Enumerable.Range(0, Math.Min(includeCount, 8)).Select(i => Name(keys, (long)((include >> (i * 8)) & 0xFF))));
                        if (version >= 2)
                        {
                            int excludeCount = reader.ReadInt32();
                            ulong exclude = reader.ReadUInt64();
                            if (excludeCount > 0)
                                combo += " (not " + string.Join("+", Enumerable.Range(0, Math.Min(excludeCount, 8)).Select(i => Name(keys, (long)((exclude >> (i * 8)) & 0xFF)))) + ")";
                        }
                        list.Add(new Binding { Text = "Key " + combo });
                        break;
                    }
                    case 3:
                        list.Add(new Binding { Text = "Mouse " + Name(mouse, reader.ReadInt32()) });
                        break;
                    case 4:
                    {
                        string control = Name(controls, reader.ReadInt32());
                        string range = Name(ranges, reader.ReadInt32());
                        list.Add(new Binding { Text = $"Unknown controller {control} ({range})", Control = control, Unknown = true });
                        break;
                    }
                    default:
                        throw new InvalidDataException($"unknown binding type {type} in action \"{name}\"");
                }
            }
            actions.Add((name, list));
        }
        if (reader.BaseStream.Position != reader.BaseStream.Length) throw new InvalidDataException("unexpected data after the last action");
        return actions;
    }
}
