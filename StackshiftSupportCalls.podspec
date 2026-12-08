Pod::Spec.new do |s|
  s.name = 'StackshiftSupportCalls'
  s.version = '0.1.0'
  s.summary = 'Stackshift Support in-app calls: WebRTC media, CallKit and PushKit.'
  s.homepage = 'https://stackshift.cloud'
  s.license = { :type => 'MIT', :file => 'LICENSE' }
  s.author = 'Stackshift Cloud Limited'
  s.source = { :git => 'https://github.com/stackshiftCloud/stackshift-support-ios.git', :tag => s.version.to_s }
  s.ios.deployment_target = '16.0'
  s.swift_version = '5.9'
  s.source_files = 'Sources/StackshiftSupportCalls/**/*.swift'
  s.frameworks = 'AVFoundation', 'CallKit', 'PushKit', 'ReplayKit', 'Network'
  s.dependency 'StackshiftSupport', s.version.to_s
  s.dependency 'WebRTC-lib', '158.0.0'
end
