/// The models Sprichst can download and run on the phone itself.
///
/// Everything here is downloaded once and then works with no internet.
/// Licences are all commercial-use friendly (Apache 2.0, Gemma terms, CC0,
/// open data); Qwen2.5 3B is left out because its licence is research-only.
library;

enum ModelKind { tutor, speechRecognition, voice }

/// One file to fetch. [archive] files are tar.bz2 and are unpacked in place.
///
/// [sha256] is the file's published checksum. A download that does not match
/// it is thrown away, so a file swapped upstream (or damaged on the way) is
/// never loaded. Hugging Face files are also pinned to a commit, not `main`.
class ModelFile {
  const ModelFile(this.url, this.name, this.bytes, this.sha256,
      {this.archive = false});

  final String url;
  final String name;
  final int bytes;
  final String sha256;
  final bool archive;
}

class OnDeviceModel {
  const OnDeviceModel({
    required this.id,
    required this.kind,
    required this.label,
    required this.description,
    required this.license,
    required this.files,
    this.minRamMb = 0,
  });

  final String id;
  final ModelKind kind;
  final String label;
  final String description;
  final String license;
  final List<ModelFile> files;

  /// Below this much RAM the model is likely to be killed by the OS or crawl.
  final int minRamMb;

  int get downloadBytes => files.fold(0, (sum, f) => sum + f.bytes);
}

const _hf = 'https://huggingface.co';
const _sherpaTts =
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models';

/// Tutor models, smallest first.
const tutorModels = <OnDeviceModel>[
  OnDeviceModel(
    id: 'qwen2.5-0.5b',
    kind: ModelKind.tutor,
    label: 'Light (Qwen2.5 0.5B)',
    description:
        'Fast and small; runs on almost any phone. Corrections are often shallow and sometimes wrong.',
    license: 'Apache 2.0',
    minRamMb: 2048,
    files: [
      ModelFile(
          '$_hf/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/9217f5db79a29953eb74d5343926648285ec7e67/qwen2.5-0.5b-instruct-q4_k_m.gguf',
          'model.gguf',
          491400032,
          '74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db'),
    ],
  ),
  OnDeviceModel(
    id: 'gemma-3-1b',
    kind: ModelKind.tutor,
    label: 'Balanced (Gemma 3 1B)',
    description:
        'Good multilingual model at a moderate size. A solid choice for most phones.',
    license: 'Gemma terms of use',
    minRamMb: 3072,
    files: [
      ModelFile(
          '$_hf/unsloth/gemma-3-1b-it-GGUF/resolve/f0b45be0aac41bd6a100a4b5734cad5f67255bfb/gemma-3-1b-it-Q4_K_M.gguf',
          'model.gguf',
          806058272,
          '8270790f3ab69fdfe860b7b64008d9a19986d8df7e407bb018184caa08798ebd'),
    ],
  ),
  OnDeviceModel(
    id: 'sprichst-tutor-1.5b',
    kind: ModelKind.tutor,
    label: 'Better (Sprichst tutor 1.5B)',
    description:
        'Qwen2.5 1.5B trained on Sprichst lessons: fixes real mistakes and leaves correct German alone. Best on phones with 6 GB of memory or more.',
    license: 'Apache 2.0',
    minRamMb: 4096,
    files: [
      ModelFile(
          '$_hf/sripathi-yadav/sprichst-tutor-qwen2.5-1.5b-gguf/resolve/5254ceaff2c2ef4cbe0ea801475138026f667011/sprichst-tutor-qwen2.5-1.5b-q4_k_m.gguf',
          'model.gguf',
          986048288,
          'e1f3606fbd0b060b24d4c8f3e563f6df1201b2559ce04152a8ccf640b3943e85'),
    ],
  ),
  OnDeviceModel(
    id: 'gemma-3-4b',
    kind: ModelKind.tutor,
    label: 'Large (Gemma 3 4B)',
    description:
        'The most capable tutor that fits on a phone. Needs a recent high-end phone with 8 GB of memory.',
    license: 'Gemma terms of use',
    minRamMb: 7168,
    files: [
      ModelFile(
          '$_hf/unsloth/gemma-3-4b-it-GGUF/resolve/5a3566e716d80f709ed7b79817eaf7733d2a1fce/gemma-3-4b-it-Q4_K_M.gguf',
          'model.gguf',
          2489894016,
          '04a43a22e8d2003deda5acc262f68ec1005fa76c735a9962a8c77042a74a7d19'),
    ],
  ),
  OnDeviceModel(
    id: 'sprichst-tutor-gemma4-small',
    kind: ModelKind.tutor,
    label: 'Sprichst tutor Small (Gemma 4 E2B)',
    description:
        'Our tutor in one 3.4 GB file for phones with 6 to 8 GB of memory. Makes more mistakes than the Large tutor.',
    license: 'Apache 2.0 (Gemma 4); tutor training CC BY-SA 4.0',
    minRamMb: 6144,
    files: [
      ModelFile(
          '$_hf/sripathi-yadav/sprichst-tutor-gemma4-gguf/resolve/$_tutorCommit/sprichst-tutor-gemma4-e2b-q4_k_m.gguf',
          'model.gguf',
          3426663872,
          '6171d674e5ceced37892ca73eff70b81958376cf97fe8c938be34a89bcb25824'),
    ],
  ),
  OnDeviceModel(
    id: 'sprichst-tutor-gemma4',
    kind: ModelKind.tutor,
    label: 'Sprichst tutor Large (Gemma 4 E4B)',
    description:
        'Our tutor in one 5.3 GB file: plays scenes, explains mistakes and answers questions about German. Needs a flagship phone with 12 GB of memory.',
    license: 'Apache 2.0 (Gemma 4); tutor training CC BY-SA 4.0',
    minRamMb: 11264,
    files: [
      ModelFile(
          '$_hf/sripathi-yadav/sprichst-tutor-gemma4-gguf/resolve/$_largeCommit/sprichst-tutor-gemma4-e4b-q4_k_m.gguf',
          'model.gguf',
          5331575232,
          '0286f02292889ff1c7f44e0bed9ae95e7b08ad3d06378a0fd4a64c2a5e2252ca'),
    ],
  ),
];

/// The commits of the tutor files on Hugging Face.
const _largeCommit = 'e02f6cd36ab166788de039117e787312476e9bdb';
const _tutorCommit = '5a616d61c386dced7c6d5e13acb3178e967e6f95';

/// Whisper models for understanding what the learner says.
/// Models the app no longer offers. Their folders are deleted on start so an
/// old download does not keep using storage; only the id matters here.
const retiredModels = <OnDeviceModel>[
  OnDeviceModel(
    id: 'qwen2.5-1.5b',
    kind: ModelKind.tutor,
    label: 'Better (Qwen2.5 1.5B)',
    description: '',
    license: 'Apache 2.0',
    minRamMb: 4096,
    files: [],
  ),
];

const speechRecognitionModels = <OnDeviceModel>[
  OnDeviceModel(
    id: 'whisper-tiny',
    kind: ModelKind.speechRecognition,
    label: 'Fast (Whisper tiny)',
    description: 'Quick, but misses more words, especially from beginners.',
    license: 'MIT',
    files: [
      ModelFile(
          '$_hf/csukuangfj/sherpa-onnx-whisper-tiny/resolve/65176e2deb88badc814a94058666cadccc29b61c/tiny-encoder.int8.onnx',
          'encoder.onnx',
          12937772,
          'd24fb083ae3b1041fc24e97971d60e280c9342201fbb67b0ab428a8b4a51a434'),
      ModelFile(
          '$_hf/csukuangfj/sherpa-onnx-whisper-tiny/resolve/65176e2deb88badc814a94058666cadccc29b61c/tiny-decoder.int8.onnx',
          'decoder.onnx',
          89855401,
          'd2fece8dd42771f1df975c6c0445770d0c292bf7547c2cae04a6c0cc57540925'),
      ModelFile(
          '$_hf/csukuangfj/sherpa-onnx-whisper-tiny/resolve/65176e2deb88badc814a94058666cadccc29b61c/tiny-tokens.txt',
          'tokens.txt',
          816730,
          'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126'),
    ],
  ),
  OnDeviceModel(
    id: 'whisper-base',
    kind: ModelKind.speechRecognition,
    label: 'Accurate (Whisper base)',
    description: 'Understands learners noticeably better. Recommended.',
    license: 'MIT',
    minRamMb: 3072,
    files: [
      ModelFile(
          '$_hf/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/base-encoder.int8.onnx',
          'encoder.onnx',
          29120534,
          '0b8fb1304b6109976038efff5ace81720e00386f3ff6b54ee8c75291ca0a1e11'),
      ModelFile(
          '$_hf/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/base-decoder.int8.onnx',
          'decoder.onnx',
          130672026,
          '9759d217388a01b3a4c7c15533201067b48ae819c4daafc8624e64b9409dc02d'),
      ModelFile(
          '$_hf/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/base-tokens.txt',
          'tokens.txt',
          816730,
          'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126'),
    ],
  ),
];

OnDeviceModel _voice(String id, int bytes, String sha256) => OnDeviceModel(
      id: id,
      kind: ModelKind.voice,
      label: id,
      description: '',
      license: '',
      files: [
        ModelFile('$_sherpaTts/vits-piper-$id.tar.bz2', 'voice.tar.bz2', bytes,
            sha256,
            archive: true),
      ],
    );

/// Piper voices, keyed by the same ids the gateway and voice picker use.
final voiceModels = <String, OnDeviceModel>{
  for (final v in [
    _voice('de_DE-thorsten-medium', 67214254,
        '50487d9c95fdf2191f31d2588569381063ba1591dcd4c7d4bdd30f12b2191714'),
    _voice('de_DE-thorsten-high', 115591546,
        'dd4ed1b0d42c30a1a4862fc2b243e8044d52b8889c9ff3d1e99e92028888bc4a'),
    _voice('de_DE-thorsten_emotional-medium', 80215792,
        '4e55e6c7ba21700b6fb71e9544e1615bb348f74114799d23395826fdb33ee6f7'),
    _voice('de_DE-kerstin-low', 67107768,
        '4bfe121d5f690a3b87acecd7ae1e70b48f4589ce6ae9f45a1809e6eb19fad97b'),
    _voice('de_DE-ramona-low', 67084795,
        '79f985c10f86c4d58205b519abc488aa65eb713d54665ff729880a02e2625a42'),
    _voice('de_DE-karlsson-low', 67100500,
        '5ba231af059746ac2052c9b7d7eaf116e07003dc6948066ab4f40951dca260af'),
    _voice('de_DE-eva_k-x_low', 26521242,
        'daec8658456d8e5ec714972f2e5a71f8a84d58b974db396f4eaeace0df06455a'),
  ])
    v.id: v,
};

/// Speaker names inside multi-speaker Piper voices.
const voiceSpeakers = {'de_DE-thorsten_emotional-medium': 'neutral'};

OnDeviceModel? findModel(String id) {
  for (final m in [...tutorModels, ...speechRecognitionModels]) {
    if (m.id == id) return m;
  }
  return voiceModels[id];
}

/// The tutor model that suits a phone with [ramMb] of memory: the biggest one
/// that leaves the OS and app enough room. Null RAM (unknown) gets Balanced.
OnDeviceModel recommendedTutor(int? ramMb) {
  if (ramMb == null) return tutorModels[1];
  if (ramMb >= 11264) return tutorModels[5];
  if (ramMb >= 6144) return tutorModels[4];
  if (ramMb >= 5120) return tutorModels[2];
  if (ramMb >= 3072) return tutorModels[1];
  return tutorModels[0];
}

OnDeviceModel recommendedSpeechRecognition(int? ramMb) =>
    (ramMb ?? 4096) >= 3072
        ? speechRecognitionModels[1]
        : speechRecognitionModels[0];

/// How a model fits this phone, for the picker.
enum ModelFit { recommended, fits, tight }

ModelFit fitFor(OnDeviceModel model, int? ramMb, OnDeviceModel recommended) {
  if (model.id == recommended.id) return ModelFit.recommended;
  if (ramMb != null && ramMb < model.minRamMb) return ModelFit.tight;
  return ModelFit.fits;
}

String formatBytes(int bytes) {
  if (bytes >= 1000 * 1000 * 1000) {
    return '${(bytes / 1e9).toStringAsFixed(1)} GB';
  }
  return '${(bytes / 1e6).round()} MB';
}
