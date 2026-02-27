#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using UnityEditor;
using UnityEditor.Build.Reporting;
using UnityEditor.Compilation;
using UnityEditor.TestTools.TestRunner.Api;
using UnityEngine;
using UnityEngine.Networking;

namespace Ironbound.Tools
{
    /// <summary>
    /// Phase-based AI integration window for Unity projects.
    /// Phase 1: Prompt -> generate -> preview diff -> write file.
    /// Phase 2: Pull recent compiler errors and request an auto-fix patch.
    /// Phase 3: Trigger EditMode tests and player build from one panel.
    /// Phase 4: Domain generators for province/event/balance seed data.
    /// </summary>
    public class AIAssistantWindow : EditorWindow
    {
        private const string PrefApiUrl = "Ironbound.AI.ApiUrl";
        private const string PrefApiKey = "Ironbound.AI.ApiKey";
        private const string PrefModel = "Ironbound.AI.Model";

        private string _apiUrl = "https://api.openai.com/v1/chat/completions";
        private string _apiKey = "";
        private string _model = "gpt-4o-mini";

        private int _selectedPhase = 0;
        private readonly string[] _phaseTabs =
        {
            "Phase 1 · Prompt->File",
            "Phase 2 · Error Auto-Fix",
            "Phase 3 · Test/Build",
            "Phase 4 · Domain Tools"
        };

        // Phase 1
        private string _targetRelativePath = "Assets/Scripts/NewSystem.cs";
        private string _prompt = "Create a deterministic province simulation manager class.";
        private string _generatedContent = string.Empty;
        private Vector2 _phase1Scroll;
        private bool _isRequestRunning;

        // Phase 2
        private readonly List<string> _recentCompilerErrors = new();
        private Vector2 _phase2Scroll;
        private string _fixTargetPath = "Assets/Scripts/NewSystem.cs";

        // Phase 3
        private string _buildOutputPath = "Builds/Windows/Ironbound.exe";
        private BuildTarget _buildTarget = BuildTarget.StandaloneWindows64;
        private BuildTargetGroup _buildTargetGroup = BuildTargetGroup.Standalone;

        // Phase 4
        private string _provinceOutputPath = "Assets/StreamingAssets/province_seed.json";
        private string _eventTemplatePath = "Assets/StreamingAssets/event_templates.json";
        private int _provinceCount = 96;

        [MenuItem("Tools/Ironbound/AI Assistant")]
        public static void ShowWindow()
        {
            var window = GetWindow<AIAssistantWindow>("AI Assistant");
            window.minSize = new Vector2(860, 620);
            window.Show();
        }

        private void OnEnable()
        {
            _apiUrl = EditorPrefs.GetString(PrefApiUrl, _apiUrl);
            _apiKey = EditorPrefs.GetString(PrefApiKey, _apiKey);
            _model = EditorPrefs.GetString(PrefModel, _model);
            CompilationPipeline.assemblyCompilationFinished += OnAssemblyCompilationFinished;
        }

        private void OnDisable()
        {
            EditorPrefs.SetString(PrefApiUrl, _apiUrl);
            EditorPrefs.SetString(PrefApiKey, _apiKey);
            EditorPrefs.SetString(PrefModel, _model);
            CompilationPipeline.assemblyCompilationFinished -= OnAssemblyCompilationFinished;
        }

        private void OnGUI()
        {
            DrawHeader();

            _selectedPhase = GUILayout.Toolbar(_selectedPhase, _phaseTabs);
            EditorGUILayout.Space(8);

            switch (_selectedPhase)
            {
                case 0:
                    DrawPhase1();
                    break;
                case 1:
                    DrawPhase2();
                    break;
                case 2:
                    DrawPhase3();
                    break;
                case 3:
                    DrawPhase4();
                    break;
            }
        }

        private void DrawHeader()
        {
            EditorGUILayout.LabelField("Ironbound AI Integration", EditorStyles.boldLabel);
            EditorGUILayout.HelpBox("Configure API once, then use phased tools for generation, auto-fix, test/build, and domain scaffolding.", MessageType.Info);

            _apiUrl = EditorGUILayout.TextField("API URL", _apiUrl);
            _model = EditorGUILayout.TextField("Model", _model);
            _apiKey = EditorGUILayout.PasswordField("API Key", _apiKey);
            EditorGUILayout.Space(6);
        }

        private void DrawPhase1()
        {
            EditorGUILayout.LabelField("Phase 1: Generate script from prompt + preview + apply", EditorStyles.boldLabel);
            _targetRelativePath = EditorGUILayout.TextField("Target Path", _targetRelativePath);
            EditorGUILayout.LabelField("Prompt");
            _prompt = EditorGUILayout.TextArea(_prompt, GUILayout.MinHeight(120));

            using (new EditorGUI.DisabledScope(_isRequestRunning || string.IsNullOrWhiteSpace(_apiKey)))
            {
                if (GUILayout.Button("Generate Draft"))
                {
                    var systemPrompt =
                        "You are a Unity gameplay engineering assistant. Return only raw C# file contents. " +
                        "Use deterministic logic where possible and concise comments.";
                    RunChatRequest(systemPrompt, _prompt, onResult =>
                    {
                        _generatedContent = onResult;
                        Repaint();
                    });
                }
            }

            if (string.IsNullOrWhiteSpace(_generatedContent))
                return;

            EditorGUILayout.Space(8);
            _phase1Scroll = EditorGUILayout.BeginScrollView(_phase1Scroll);
            EditorGUILayout.LabelField("Diff Preview", EditorStyles.boldLabel);
            var existing = ReadFileSafe(_targetRelativePath);
            foreach (var line in BuildSimpleDiff(existing, _generatedContent))
            {
                var style = new GUIStyle(EditorStyles.label);
                if (line.StartsWith("+")) style.normal.textColor = new Color(0.2f, 0.8f, 0.2f);
                if (line.StartsWith("-")) style.normal.textColor = new Color(0.9f, 0.35f, 0.35f);
                EditorGUILayout.LabelField(line, style);
            }
            EditorGUILayout.EndScrollView();

            using (new EditorGUI.DisabledScope(_isRequestRunning))
            {
                if (GUILayout.Button("Apply To File"))
                {
                    WriteFileSafe(_targetRelativePath, _generatedContent);
                }
            }
        }

        private void DrawPhase2()
        {
            EditorGUILayout.LabelField("Phase 2: Read compiler errors and request auto-fix", EditorStyles.boldLabel);
            _fixTargetPath = EditorGUILayout.TextField("Fix Target Path", _fixTargetPath);

            if (GUILayout.Button("Refresh Compiler Errors"))
            {
                RefreshCompilerErrorsFromConsole();
            }

            _phase2Scroll = EditorGUILayout.BeginScrollView(_phase2Scroll, GUILayout.Height(180));
            if (_recentCompilerErrors.Count == 0)
            {
                EditorGUILayout.HelpBox("No compiler errors captured yet.", MessageType.None);
            }
            else
            {
                foreach (var err in _recentCompilerErrors)
                    EditorGUILayout.LabelField("• " + err);
            }
            EditorGUILayout.EndScrollView();

            using (new EditorGUI.DisabledScope(_isRequestRunning || _recentCompilerErrors.Count == 0 || string.IsNullOrWhiteSpace(_apiKey)))
            {
                if (GUILayout.Button("Auto-Fix Target File"))
                {
                    var current = ReadFileSafe(_fixTargetPath);
                    var userPrompt = new StringBuilder()
                        .AppendLine("Fix this C# file using these compiler errors.")
                        .AppendLine("Return full corrected file content only.")
                        .AppendLine("Errors:")
                        .AppendLine(string.Join("\n", _recentCompilerErrors))
                        .AppendLine("Current file:")
                        .AppendLine(current)
                        .ToString();

                    RunChatRequest("You fix Unity C# compile errors.", userPrompt, onResult =>
                    {
                        _generatedContent = onResult;
                        _targetRelativePath = _fixTargetPath;
                        _selectedPhase = 0;
                        Repaint();
                    });
                }
            }
        }

        private void DrawPhase3()
        {
            EditorGUILayout.LabelField("Phase 3: Test and build hooks", EditorStyles.boldLabel);
            EditorGUILayout.HelpBox("Run EditMode tests and create a player build directly from the assistant panel.", MessageType.None);

            if (GUILayout.Button("Run EditMode Tests"))
            {
                RunEditModeTests();
            }

            EditorGUILayout.Space(8);
            _buildTarget = (BuildTarget)EditorGUILayout.EnumPopup("Build Target", _buildTarget);
            _buildTargetGroup = BuildPipeline.GetBuildTargetGroup(_buildTarget);
            _buildOutputPath = EditorGUILayout.TextField("Build Output", _buildOutputPath);

            if (GUILayout.Button("Build Player"))
            {
                BuildPlayer();
            }
        }

        private void DrawPhase4()
        {
            EditorGUILayout.LabelField("Phase 4: Domain tools", EditorStyles.boldLabel);
            EditorGUILayout.HelpBox("Generate starter province/event/balance JSON assets for the simulation layer.", MessageType.None);

            _provinceCount = EditorGUILayout.IntSlider("Province Count", _provinceCount, 16, 256);
            _provinceOutputPath = EditorGUILayout.TextField("Province Output", _provinceOutputPath);
            _eventTemplatePath = EditorGUILayout.TextField("Event Template Output", _eventTemplatePath);

            if (GUILayout.Button("Generate Province Seed JSON"))
            {
                var json = GenerateProvinceSeedJson(_provinceCount);
                WriteFileSafe(_provinceOutputPath, json);
            }

            if (GUILayout.Button("Generate Event Template JSON"))
            {
                var json = GenerateEventTemplateJson();
                WriteFileSafe(_eventTemplatePath, json);
            }
        }

        private void RunChatRequest(string systemPrompt, string userPrompt, Action<string> onResult)
        {
            if (_isRequestRunning)
                return;

            _isRequestRunning = true;
            var payload = new ChatRequest
            {
                model = _model,
                messages = new[]
                {
                    new ChatMessage { role = "system", content = systemPrompt },
                    new ChatMessage { role = "user", content = userPrompt }
                }
            };

            var json = JsonUtility.ToJson(payload);
            var request = new UnityWebRequest(_apiUrl, UnityWebRequest.kHttpVerbPOST);
            var bodyRaw = Encoding.UTF8.GetBytes(json);
            request.uploadHandler = new UploadHandlerRaw(bodyRaw);
            request.downloadHandler = new DownloadHandlerBuffer();
            request.SetRequestHeader("Content-Type", "application/json");
            request.SetRequestHeader("Authorization", "Bearer " + _apiKey);

            var operation = request.SendWebRequest();
            operation.completed += _ =>
            {
                _isRequestRunning = false;
                if (request.result != UnityWebRequest.Result.Success)
                {
                    Debug.LogError("AI request failed: " + request.error + "\n" + request.downloadHandler.text);
                    request.Dispose();
                    return;
                }

                var response = JsonUtility.FromJson<ChatResponse>(request.downloadHandler.text);
                var content = response?.choices?.FirstOrDefault()?.message?.content ?? string.Empty;
                onResult?.Invoke(content.Trim());
                request.Dispose();
            };
        }

        private static IEnumerable<string> BuildSimpleDiff(string existing, string generated)
        {
            var oldLines = (existing ?? string.Empty).Replace("\r", string.Empty).Split('\n');
            var newLines = (generated ?? string.Empty).Replace("\r", string.Empty).Split('\n');
            var max = Math.Max(oldLines.Length, newLines.Length);

            for (var i = 0; i < max; i++)
            {
                var oldLine = i < oldLines.Length ? oldLines[i] : null;
                var newLine = i < newLines.Length ? newLines[i] : null;

                if (oldLine == newLine)
                {
                    if (oldLine != null)
                        yield return "  " + oldLine;
                    continue;
                }

                if (oldLine != null)
                    yield return "- " + oldLine;
                if (newLine != null)
                    yield return "+ " + newLine;
            }
        }

        private static string ReadFileSafe(string relativePath)
        {
            var full = Path.Combine(Directory.GetCurrentDirectory(), relativePath);
            return File.Exists(full) ? File.ReadAllText(full) : string.Empty;
        }

        private static void WriteFileSafe(string relativePath, string content)
        {
            var full = Path.Combine(Directory.GetCurrentDirectory(), relativePath);
            var dir = Path.GetDirectoryName(full);
            if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
                Directory.CreateDirectory(dir);

            File.WriteAllText(full, content);
            AssetDatabase.Refresh();
            Debug.Log("Wrote file: " + relativePath);
        }

        private void RefreshCompilerErrorsFromConsole()
        {
            _recentCompilerErrors.Clear();
            var logs = CompilationPipeline.GetAssemblies();
            foreach (var asm in logs)
            {
                // Assemblies themselves do not carry diagnostics; this nudge intentionally
                // keeps the window independent from internal UnityEditor log reflection APIs.
                if (asm == null) continue;
            }

            var editorLogPath = GetEditorLogPath();
            if (!File.Exists(editorLogPath))
            {
                _recentCompilerErrors.Add("Editor log not found: " + editorLogPath);
                return;
            }

            var lines = File.ReadAllLines(editorLogPath);
            foreach (var line in lines.Reverse())
            {
                if (_recentCompilerErrors.Count >= 20) break;
                if (line.Contains("error CS")) _recentCompilerErrors.Add(line.Trim());
            }

            _recentCompilerErrors.Reverse();
        }

        private static string GetEditorLogPath()
        {
            if (Application.platform == RuntimePlatform.WindowsEditor)
                return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Unity/Editor/Editor.log");
            if (Application.platform == RuntimePlatform.OSXEditor)
                return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Personal), "Library/Logs/Unity/Editor.log");
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Personal), ".config/unity3d/Editor.log");
        }

        private static void RunEditModeTests()
        {
            var api = ScriptableObject.CreateInstance<TestRunnerApi>();
            var filter = new Filter { testMode = TestMode.EditMode };
            api.Execute(new ExecutionSettings(filter));
            Debug.Log("Triggered EditMode tests.");
        }

        private void BuildPlayer()
        {
            var scenes = EditorBuildSettings.scenes.Where(s => s.enabled).Select(s => s.path).ToArray();
            if (scenes.Length == 0)
            {
                Debug.LogError("No enabled scenes found in Build Settings.");
                return;
            }

            var options = new BuildPlayerOptions
            {
                scenes = scenes,
                locationPathName = _buildOutputPath,
                target = _buildTarget,
                targetGroup = _buildTargetGroup,
                options = BuildOptions.None
            };

            var report = BuildPipeline.BuildPlayer(options);
            var result = report.summary.result;
            Debug.Log($"Build finished with status: {result}. Output: {_buildOutputPath}");
        }

        private static string GenerateProvinceSeedJson(int count)
        {
            var provinceList = new List<ProvinceSeed>();
            var rng = new System.Random(1337);

            for (var i = 0; i < count; i++)
            {
                provinceList.Add(new ProvinceSeed
                {
                    id = i,
                    name = $"Province_{i:000}",
                    population = rng.Next(800, 9000),
                    danger = rng.Next(5, 90),
                    prosperity = rng.Next(10, 95),
                    faith = rng.Next(0, 100),
                    magic = rng.Next(0, 100)
                });
            }

            var wrapper = new ProvinceSeedWrapper { provinces = provinceList.ToArray() };
            return JsonUtility.ToJson(wrapper, true);
        }

        private static string GenerateEventTemplateJson()
        {
            var templates = new EventTemplateWrapper
            {
                templates = new[]
                {
                    new EventTemplate { key = "war_declared", severity = "major", text = "{factionA} has declared war on {factionB}." },
                    new EventTemplate { key = "necromancer_rises", severity = "major", text = "The dead stir in {province}." },
                    new EventTemplate { key = "dragon_sighted", severity = "critical", text = "A vast shadow circles above {province}." },
                    new EventTemplate { key = "trade_boom", severity = "moderate", text = "Markets surge in {province}." }
                }
            };
            return JsonUtility.ToJson(templates, true);
        }

        private void OnAssemblyCompilationFinished(string assemblyPath, CompilerMessage[] messages)
        {
            foreach (var message in messages)
            {
                if (message.type != CompilerMessageType.Error) continue;
                var formatted = $"{Path.GetFileName(message.file)}({message.line},{message.column}): {message.message}";
                if (!_recentCompilerErrors.Contains(formatted))
                    _recentCompilerErrors.Add(formatted);
            }

            if (_recentCompilerErrors.Count > 50)
                _recentCompilerErrors.RemoveRange(0, _recentCompilerErrors.Count - 50);
        }

        [Serializable]
        private class ChatRequest
        {
            public string model;
            public ChatMessage[] messages;
        }

        [Serializable]
        private class ChatMessage
        {
            public string role;
            public string content;
        }

        [Serializable]
        private class ChatResponse
        {
            public Choice[] choices;
        }

        [Serializable]
        private class Choice
        {
            public ChatMessage message;
        }

        [Serializable]
        private class ProvinceSeedWrapper
        {
            public ProvinceSeed[] provinces;
        }

        [Serializable]
        private class ProvinceSeed
        {
            public int id;
            public string name;
            public int population;
            public int danger;
            public int prosperity;
            public int faith;
            public int magic;
        }

        [Serializable]
        private class EventTemplateWrapper
        {
            public EventTemplate[] templates;
        }

        [Serializable]
        private class EventTemplate
        {
            public string key;
            public string severity;
            public string text;
        }
    }
}
#endif
