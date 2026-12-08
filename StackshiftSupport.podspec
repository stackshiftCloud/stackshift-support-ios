Pod::Spec.new do |s|
  s.name = 'StackshiftSupport'
  s.version = '0.1.0'
  s.summary = 'Stackshift Support messenger for iOS: client, session storage and SwiftUI conversation UI.'
  s.homepage = 'https://stackshift.cloud'
  s.license = { :type => 'MIT', :file => 'LICENSE' }
  s.author = 'Stackshift Cloud Limited'
  s.source = { :git => 'https://github.com/stackshiftCloud/stackshift-support-ios.git', :tag => s.version.to_s }
  s.ios.deployment_target = '16.0'
  s.osx.deployment_target = '13.0'
  s.swift_version = '6.0'
  s.source_files = 'Sources/StackshiftSupport/**/*.swift'
end
