class EffortOption {
  final String id;
  final String label;
  final String? description;

  const EffortOption({
    required this.id,
    required this.label,
    this.description,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    if (description != null) 'description': description,
  };

  factory EffortOption.fromJson(Map<String, dynamic> json) => EffortOption(
    id: json['id'] as String,
    label: json['label'] as String? ?? json['id'] as String,
    description: json['description'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is EffortOption && other.id == id && other.label == label;

  @override
  int get hashCode => Object.hash(id, label);
}

class ModelOption {
  final String id;
  final String label;
  final String? description;
  final List<EffortOption> supportedEfforts;
  final String? defaultEffortId;

  const ModelOption({
    required this.id,
    required this.label,
    this.description,
    this.supportedEfforts = const [],
    this.defaultEffortId,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    if (description != null) 'description': description,
    if (supportedEfforts.isNotEmpty)
      'supportedEfforts': supportedEfforts.map((e) => e.toJson()).toList(),
    if (defaultEffortId != null) 'defaultEffortId': defaultEffortId,
  };

  factory ModelOption.fromJson(Map<String, dynamic> json) => ModelOption(
    id: json['id'] as String,
    label: json['label'] as String? ?? json['id'] as String,
    description: json['description'] as String?,
    supportedEfforts: (json['supportedEfforts'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(EffortOption.fromJson)
        .toList(),
    defaultEffortId: json['defaultEffortId'] as String?,
  );
}

class ModeOption {
  final String id;
  final String label;
  final String? description;
  final bool isRisky;

  const ModeOption({
    required this.id,
    required this.label,
    this.description,
    this.isRisky = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    if (description != null) 'description': description,
    if (isRisky) 'isRisky': true,
  };

  factory ModeOption.fromJson(Map<String, dynamic> json) => ModeOption(
    id: json['id'] as String,
    label: json['label'] as String? ?? json['id'] as String,
    description: json['description'] as String?,
    isRisky: json['isRisky'] == true,
  );
}

class ImageCapabilities {
  final bool supported;
  final List<String> mediaTypes;
  final int maxImageBytes;
  final int maxMessageImageBytes;
  final int maxImagesPerMessage;
  final int maxDimension;

  const ImageCapabilities({
    this.supported = false,
    this.mediaTypes = const [
      'image/png',
      'image/jpeg',
      'image/gif',
      'image/webp',
    ],
    this.maxImageBytes = 5 * 1024 * 1024,
    this.maxMessageImageBytes = 16 * 1024 * 1024,
    this.maxImagesPerMessage = 8,
    this.maxDimension = 2048,
  });

  static const ImageCapabilities unsupported = ImageCapabilities(
    supported: false,
  );

  Map<String, dynamic> toJson() => {
    'supported': supported,
    'mediaTypes': mediaTypes,
    'maxImageBytes': maxImageBytes,
    'maxMessageImageBytes': maxMessageImageBytes,
    'maxImagesPerMessage': maxImagesPerMessage,
    'maxDimension': maxDimension,
  };

  factory ImageCapabilities.fromJson(Map<String, dynamic> json) =>
      ImageCapabilities(
        supported: json['supported'] == true,
        mediaTypes:
            (json['mediaTypes'] as List?)?.map((e) => e.toString()).toList() ??
            const ['image/png', 'image/jpeg', 'image/gif', 'image/webp'],
        maxImageBytes: json['maxImageBytes'] as int? ?? 5 * 1024 * 1024,
        maxMessageImageBytes:
            json['maxMessageImageBytes'] as int? ?? 16 * 1024 * 1024,
        maxImagesPerMessage: json['maxImagesPerMessage'] as int? ?? 8,
        maxDimension: json['maxDimension'] as int? ?? 2048,
      );
}

class SlashCommandSpec {
  final String name;
  final String description;
  final String? argumentHint;
  final bool isBuiltIn;

  const SlashCommandSpec({
    required this.name,
    required this.description,
    this.argumentHint,
    this.isBuiltIn = false,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'description': description,
    if (argumentHint != null) 'argumentHint': argumentHint,
    if (isBuiltIn) 'isBuiltIn': true,
  };

  factory SlashCommandSpec.fromJson(Map<String, dynamic> json) =>
      SlashCommandSpec(
        name: json['name'] as String,
        description: json['description'] as String? ?? '',
        argumentHint: json['argumentHint'] as String?,
        isBuiltIn: json['isBuiltIn'] == true,
      );
}

class AgentCapabilities {
  final String? currentModelId;
  final List<ModelOption> models;
  final String? currentEffortId;
  final List<EffortOption> efforts;
  final String? currentModeId;
  final List<ModeOption> modes;
  final ImageCapabilities images;
  final List<SlashCommandSpec> commands;
  final bool supportsPlanMode;
  final String? runtimeFlavor;

  const AgentCapabilities({
    this.currentModelId,
    this.models = const [],
    this.currentEffortId,
    this.efforts = const [],
    this.currentModeId,
    this.modes = const [],
    this.images = ImageCapabilities.unsupported,
    this.commands = const [],
    this.supportsPlanMode = false,
    this.runtimeFlavor,
  });

  static const AgentCapabilities empty = AgentCapabilities();

  ModelOption? get currentModel {
    if (currentModelId == null) return models.isEmpty ? null : models.first;
    for (final m in models) {
      if (m.id == currentModelId) return m;
    }
    return null;
  }

  List<EffortOption> get activeEfforts {
    final modelEfforts = currentModel?.supportedEfforts;
    if (modelEfforts != null && modelEfforts.isNotEmpty) return modelEfforts;
    return efforts;
  }

  String? get currentModelLabel => currentModel?.label ?? currentModelId;

  String? get currentEffortLabel {
    if (currentEffortId == null) return null;
    for (final e in activeEfforts) {
      if (e.id == currentEffortId) return e.label;
    }
    return currentEffortId;
  }

  ModeOption? get currentMode {
    if (currentModeId == null) return null;
    for (final m in modes) {
      if (m.id == currentModeId) return m;
    }
    return null;
  }

  AgentCapabilities copyWith({
    String? currentModelId,
    bool clearModel = false,
    List<ModelOption>? models,
    String? currentEffortId,
    bool clearEffort = false,
    List<EffortOption>? efforts,
    String? currentModeId,
    bool clearMode = false,
    List<ModeOption>? modes,
    ImageCapabilities? images,
    List<SlashCommandSpec>? commands,
    bool? supportsPlanMode,
    String? runtimeFlavor,
  }) {
    return AgentCapabilities(
      currentModelId: clearModel ? null : (currentModelId ?? this.currentModelId),
      models: models ?? this.models,
      currentEffortId: clearEffort
          ? null
          : (currentEffortId ?? this.currentEffortId),
      efforts: efforts ?? this.efforts,
      currentModeId: clearMode ? null : (currentModeId ?? this.currentModeId),
      modes: modes ?? this.modes,
      images: images ?? this.images,
      commands: commands ?? this.commands,
      supportsPlanMode: supportsPlanMode ?? this.supportsPlanMode,
      runtimeFlavor: runtimeFlavor ?? this.runtimeFlavor,
    );
  }

  Map<String, dynamic> toJson() => {
    if (currentModelId != null) 'currentModelId': currentModelId,
    'models': models.map((m) => m.toJson()).toList(),
    if (currentEffortId != null) 'currentEffortId': currentEffortId,
    'efforts': efforts.map((e) => e.toJson()).toList(),
    if (currentModeId != null) 'currentModeId': currentModeId,
    'modes': modes.map((m) => m.toJson()).toList(),
    'images': images.toJson(),
    'commands': commands.map((c) => c.toJson()).toList(),
    'supportsPlanMode': supportsPlanMode,
    if (runtimeFlavor != null) 'runtimeFlavor': runtimeFlavor,
  };

  factory AgentCapabilities.fromJson(Map<String, dynamic> json) =>
      AgentCapabilities(
        currentModelId: json['currentModelId'] as String?,
        models: (json['models'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ModelOption.fromJson)
            .toList(),
        currentEffortId: json['currentEffortId'] as String?,
        efforts: (json['efforts'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(EffortOption.fromJson)
            .toList(),
        currentModeId: json['currentModeId'] as String?,
        modes: (json['modes'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ModeOption.fromJson)
            .toList(),
        images: json['images'] is Map<String, dynamic>
            ? ImageCapabilities.fromJson(json['images'] as Map<String, dynamic>)
            : ImageCapabilities.unsupported,
        commands: (json['commands'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SlashCommandSpec.fromJson)
            .toList(),
        supportsPlanMode: json['supportsPlanMode'] == true,
        runtimeFlavor: json['runtimeFlavor'] as String?,
      );
}

class BackendDefaults {
  final String? modelId;
  final String? effortId;
  final String? modeId;

  const BackendDefaults({this.modelId, this.effortId, this.modeId});

  Map<String, dynamic> toJson() => {
    if (modelId != null) 'modelId': modelId,
    if (effortId != null) 'effortId': effortId,
    if (modeId != null) 'modeId': modeId,
  };

  factory BackendDefaults.fromJson(Map<String, dynamic> json) =>
      BackendDefaults(
        modelId: json['modelId'] as String?,
        effortId: json['effortId'] as String?,
        modeId: json['modeId'] as String?,
      );
}
