Pod::Spec.new do |s|
  s.name             = 'magic_speech'
  s.version          = '1.0.0'
  s.summary          = 'On-device speech to text for Flutter: the check that iOS recognises a locale itself.'
  s.description      = <<-DESC
Answers the magic_speech/on_device channel, so a listen starts only where the audio stays on the device.
                       DESC
  s.homepage         = 'https://anilcancakir.com/magic/speech'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Anılcan Çakır' => 'anilcan.cakir@gmail.com' }

  s.source           = { :path => '.' }
  s.source_files     = 'magic_speech/Sources/magic_speech/**/*'

  s.dependency 'Flutter'

  s.platform = :ios, '13.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
