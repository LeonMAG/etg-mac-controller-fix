// ProConMod: Nintendo Switch Pro Controller support for Enter the Gungeon on macOS.
// Reads the controller through Apple's GameController framework (ProConBridge.bundle)
// and feeds it to InControl as a regular, known controller.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using InControl;
using UnityEngine;

namespace ProConMod
{
    public static class Bootstrap
    {
        // Called by InControl.InputManager.SetupInternal (patched) every time InControl sets up.
        public static void Init()
        {
            try
            {
                InputManager.AddDeviceManager(new ProConDeviceManager());
                Debug.Log("[ProConMod] Device manager registered.");
            }
            catch (Exception e)
            {
                Debug.LogError("[ProConMod] Init failed: " + e);
            }
        }
    }

    internal static class Bridge
    {
        [DllImport("ProConBridge")] public static extern int PCB_Init();
        [DllImport("ProConBridge")] public static extern int PCB_Poll([In, Out] float[] buffer, int maxControllers);
        [DllImport("ProConBridge")] public static extern int PCB_Describe([In, Out] byte[] buffer, int length);

        public static string Describe()
        {
            var b = new byte[2048];
            int n = PCB_Describe(b, b.Length);
            int len = Array.IndexOf(b, (byte)0);
            if (len < 0) len = b.Length;
            return n + " controller(s): " + System.Text.Encoding.UTF8.GetString(b, 0, len);
        }
    }

    public class ProConDeviceManager : InputDeviceManager
    {
        public const int Stride = 24;
        const int MaxControllers = 4;

        readonly float[] buffer = new float[Stride * MaxControllers];
        readonly Dictionary<int, ProConDevice> byId = new Dictionary<int, ProConDevice>();
        readonly List<int> seen = new List<int>();
        readonly List<int> gone = new List<int>();
        readonly List<InputDevice> toDetach = new List<InputDevice>();
        bool bridgeOk;
        float nextDescribeTime;

        public ProConDeviceManager()
        {
            try
            {
                Bridge.PCB_Init();
                bridgeOk = true;
                Debug.Log("[ProConMod] Native bridge loaded.");
            }
            catch (Exception e)
            {
                Debug.LogError("[ProConMod] Native bridge could not be loaded: " + e.Message);
            }
        }

        public override void Update(ulong updateTick, float deltaTime)
        {
            if (!bridgeOk) return;

            int count;
            try
            {
                count = Bridge.PCB_Poll(buffer, MaxControllers);
            }
            catch (Exception e)
            {
                bridgeOk = false;
                Debug.LogError("[ProConMod] Native bridge failed: " + e.Message);
                return;
            }

            // Log what the GameController framework sees during the first seconds, for diagnosis.
            if (Time.realtimeSinceStartup < 60f && Time.realtimeSinceStartup >= nextDescribeTime)
            {
                nextDescribeTime = Time.realtimeSinceStartup + 10f;
                try { Debug.Log("[ProConMod] GameController sees " + Bridge.Describe()); } catch { }
            }

            seen.Clear();
            for (int i = 0; i < count; i++)
            {
                int offset = i * Stride;
                int id = (int)buffer[offset];
                seen.Add(id);
                ProConDevice device;
                if (!byId.TryGetValue(id, out device))
                {
                    device = new ProConDevice(id);
                    byId[id] = device;
                    devices.Add(device);
                    InputManager.AttachDevice(device);
                    Debug.Log("[ProConMod] Attached Switch Pro Controller #" + id);
                }
                device.SetState(buffer, offset);
            }

            gone.Clear();
            foreach (var pair in byId)
                if (!seen.Contains(pair.Key)) gone.Add(pair.Key);
            foreach (int id in gone)
            {
                var device = byId[id];
                byId.Remove(id);
                devices.Remove(device);
                InputManager.DetachDevice(device);
                Debug.Log("[ProConMod] Detached Switch Pro Controller #" + id);
            }

            // While a Pro Controller is handled here, drop the unusable raw HID copies that
            // Unity's legacy input creates for it, so they cannot steal the active device.
            if (byId.Count > 0)
            {
                toDetach.Clear();
                foreach (var d in InputManager.Devices)
                {
                    if (d is ProConDevice) continue;
                    string name = d.Name ?? "";
                    if (d.IsUnknown && (name.IndexOf("Pro Controller", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                        name.IndexOf("Microsoft GamePad", StringComparison.OrdinalIgnoreCase) >= 0))
                        toDetach.Add(d);
                }
                foreach (var d in toDetach)
                {
                    InputManager.DetachDevice(d);
                    Debug.Log("[ProConMod] Hid duplicate raw device: " + d.Name);
                }
            }
        }

        public override void Destroy()
        {
            foreach (var device in byId.Values) InputManager.DetachDevice(device);
            byId.Clear();
            devices.Clear();
        }
    }

    public class ProConDevice : InputDevice
    {
        readonly float[] s = new float[ProConDeviceManager.Stride];

        public ProConDevice(int id) : base("Nintendo Switch Pro Controller")
        {
            Meta = "Nintendo Switch Pro Controller (ProConMod #" + id + ")";
            DeviceClass = InputDeviceClass.Controller;
            DeviceStyle = InputDeviceStyle.NintendoSwitch;
            ControllerSymbology = GameOptions.ControllerSymbology.Switch;

            AddControl(InputControlType.LeftStickLeft, "Left Stick Left");
            AddControl(InputControlType.LeftStickRight, "Left Stick Right");
            AddControl(InputControlType.LeftStickUp, "Left Stick Up");
            AddControl(InputControlType.LeftStickDown, "Left Stick Down");
            AddControl(InputControlType.RightStickLeft, "Right Stick Left");
            AddControl(InputControlType.RightStickRight, "Right Stick Right");
            AddControl(InputControlType.RightStickUp, "Right Stick Up");
            AddControl(InputControlType.RightStickDown, "Right Stick Down");
            AddControl(InputControlType.DPadUp, "DPad Up");
            AddControl(InputControlType.DPadDown, "DPad Down");
            AddControl(InputControlType.DPadLeft, "DPad Left");
            AddControl(InputControlType.DPadRight, "DPad Right");
            AddControl(InputControlType.Action1, "A");
            AddControl(InputControlType.Action2, "B");
            AddControl(InputControlType.Action3, "X");
            AddControl(InputControlType.Action4, "Y");
            AddControl(InputControlType.LeftBumper, "L");
            AddControl(InputControlType.RightBumper, "R");
            AddControl(InputControlType.LeftTrigger, "ZL");
            AddControl(InputControlType.RightTrigger, "ZR");
            AddControl(InputControlType.LeftStickButton, "Left Stick Button");
            AddControl(InputControlType.RightStickButton, "Right Stick Button");
            AddControl(InputControlType.Plus, "Plus");
            AddControl(InputControlType.Minus, "Minus");
            AddControl(InputControlType.Home, "Home");
        }

        public void SetState(float[] buffer, int offset)
        {
            Array.Copy(buffer, offset, s, 0, s.Length);
        }

        public override void Update(ulong updateTick, float deltaTime)
        {
            float lx = s[1], ly = s[2], rx = s[3], ry = s[4];
            UpdateWithValue(InputControlType.LeftStickLeft, Mathf.Max(0f, -lx), updateTick, deltaTime);
            UpdateWithValue(InputControlType.LeftStickRight, Mathf.Max(0f, lx), updateTick, deltaTime);
            UpdateWithValue(InputControlType.LeftStickUp, Mathf.Max(0f, ly), updateTick, deltaTime);
            UpdateWithValue(InputControlType.LeftStickDown, Mathf.Max(0f, -ly), updateTick, deltaTime);
            UpdateWithValue(InputControlType.RightStickLeft, Mathf.Max(0f, -rx), updateTick, deltaTime);
            UpdateWithValue(InputControlType.RightStickRight, Mathf.Max(0f, rx), updateTick, deltaTime);
            UpdateWithValue(InputControlType.RightStickUp, Mathf.Max(0f, ry), updateTick, deltaTime);
            UpdateWithValue(InputControlType.RightStickDown, Mathf.Max(0f, -ry), updateTick, deltaTime);

            // GameController reports face buttons by position, Xbox style (A = bottom,
            // B = right, X = left, Y = top). Map them by the letters printed on the
            // Nintendo controller instead: Nintendo A (right) -> Action1 ("A"),
            // B (bottom) -> Action2, X (top) -> Action3, Y (left) -> Action4.
            UpdateWithState(InputControlType.Action1, s[6] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.Action2, s[5] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.Action3, s[8] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.Action4, s[7] > 0.5f, updateTick, deltaTime);

            UpdateWithState(InputControlType.LeftBumper, s[9] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.RightBumper, s[10] > 0.5f, updateTick, deltaTime);
            UpdateWithValue(InputControlType.LeftTrigger, s[11], updateTick, deltaTime);
            UpdateWithValue(InputControlType.RightTrigger, s[12], updateTick, deltaTime);

            UpdateWithState(InputControlType.DPadUp, s[13] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.DPadDown, s[14] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.DPadLeft, s[15] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.DPadRight, s[16] > 0.5f, updateTick, deltaTime);

            UpdateWithState(InputControlType.LeftStickButton, s[17] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.RightStickButton, s[18] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.Plus, s[19] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.Minus, s[20] > 0.5f, updateTick, deltaTime);
            UpdateWithState(InputControlType.Home, s[21] > 0.5f, updateTick, deltaTime);
        }
    }
}
