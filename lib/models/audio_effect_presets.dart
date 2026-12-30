class AudioEffectPreset {
  const AudioEffectPreset({required this.name, required this.levels});

  final String name;
  final List<int> levels;
}

class AudioEffectProfile {
  const AudioEffectProfile({
    required this.name,
    required this.description,
    required this.eqLevels,
    this.bassBoost = false,
    this.bassStrength = 0,
    this.surround = false,
    this.surroundStrength = 0,
  });

  final String name;
  final String description;
  final List<int> eqLevels;
  final bool bassBoost;

  final double bassStrength;
  final bool surround;

  final double surroundStrength;
}

const kEqualizerPresets = [
  AudioEffectPreset(name: '平直', levels: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),

  AudioEffectPreset(
    name: '流行',
    levels: [0, 100, 250, 350, 300, 150, 100, 150, 250, 250],
  ),

  AudioEffectPreset(
    name: '摇滚',
    levels: [400, 300, 100, -150, -200, -100, 200, 400, 450, 450],
  ),

  AudioEffectPreset(
    name: '人声',
    levels: [-250, -150, 0, 250, 450, 500, 350, 150, 0, -150],
  ),

  AudioEffectPreset(
    name: '低音',
    levels: [800, 700, 500, 250, 0, -100, -150, -200, -250, -300],
  ),

  AudioEffectPreset(
    name: '古典',
    levels: [300, 250, 150, 0, 0, 0, 100, 200, 250, 300],
  ),

  AudioEffectPreset(
    name: '电子',
    levels: [650, 500, 150, -100, -150, 0, 300, 500, 600, 700],
  ),

  AudioEffectPreset(
    name: '舞曲',
    levels: [500, 400, 150, 0, -150, -300, -150, 150, 350, 450],
  ),

  AudioEffectPreset(
    name: '爵士',
    levels: [250, 200, 100, 0, 100, 150, 100, 150, 250, 250],
  ),

  AudioEffectPreset(
    name: '金属',
    levels: [450, 300, 50, -200, -250, -150, 150, 350, 450, 500],
  ),

  AudioEffectPreset(
    name: '民谣',
    levels: [100, 150, 250, 300, 250, 150, 100, 100, 150, 200],
  ),

  AudioEffectPreset(
    name: '嘻哈',
    levels: [650, 550, 300, 50, -100, -100, 100, 250, 400, 450],
  ),

  AudioEffectPreset(
    name: '乡村',
    levels: [200, 250, 200, 50, -50, 0, 150, 250, 300, 250],
  ),

  AudioEffectPreset(
    name: '蓝调',
    levels: [200, 250, 150, 50, 100, 200, 250, 250, 200, 150],
  ),

  AudioEffectPreset(
    name: 'R&B',
    levels: [550, 450, 200, 0, -100, -50, 150, 300, 350, 300],
  ),

  AudioEffectPreset(
    name: '柔和',
    levels: [0, 0, 50, 100, 200, 250, 200, 100, -50, -150],
  ),
];

const kAudioEffectProfiles = [
  AudioEffectProfile(
    name: '全景环绕',
    description: '声场展宽 + 轻低音，空间感拉满',
    eqLevels: [200, 150, 50, 0, -50, 0, 100, 200, 250, 200],
    bassBoost: true,
    bassStrength: 0.3,
    surround: true,
    surroundStrength: 0.85,
  ),

  AudioEffectProfile(
    name: '3D丽音',
    description: '均衡声场，细节通透氛围感',
    eqLevels: [150, 100, 50, 0, 100, 100, 50, 100, 150, 150],
    bassBoost: true,
    bassStrength: 0.2,
    surround: true,
    surroundStrength: 0.6,
  ),

  AudioEffectProfile(
    name: '超重低音',
    description: '低频大幅增强，节奏冲击力',
    eqLevels: [900, 800, 600, 250, 0, -100, -150, -200, -150, -100],
    bassBoost: true,
    bassStrength: 0.95,
  ),

  AudioEffectProfile(
    name: '纯净人声',
    description: '中频突出，人声干净靠前',
    eqLevels: [-200, -100, 50, 250, 450, 550, 400, 150, 0, -100],
  ),

  AudioEffectProfile(
    name: '现场演唱会',
    description: '环绕声场还原现场氛围',
    eqLevels: [300, 200, 80, -80, -150, 0, 200, 300, 350, 300],
    bassBoost: true,
    bassStrength: 0.35,
    surround: true,
    surroundStrength: 0.6,
  ),

  AudioEffectProfile(
    name: '深夜舒缓',
    description: '压低高频，夜间久听不累',
    eqLevels: [-100, 0, 100, 200, 250, 150, 50, -50, -150, -300],
    bassBoost: true,
    bassStrength: 0.15,
  ),
];
