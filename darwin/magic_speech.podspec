Pod::Spec.new do |s|
  s.name             = 'magic_speech'
  s.version          = '1.0.0'
  s.summary          = 'On-device speech to text for Flutter: the iOS and macOS recogniser, held to the device.'
  s.description      = <<-DESC
Opens the microphone with SFSpeechRecognizer only for a locale the system recognises on the device itself.
                       DESC
  s.homepage         = 'https://anilcancakir.com/magic/speech'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Anılcan Çakır' => 'anilcan.cakir@gmail.com' }

  s.source           = { :path => '.' }
  s.source_files     = 'magic_speech/Sources/magic_speech/**/*'

  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'

  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
