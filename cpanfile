# The code uses the defined-or operator (//); 5.010 is also what IO::K8s asks.
requires 'perl', '5.010';

requires 'LWP::UserAgent';
requires 'LWP::Protocol::https';
# SSL_ca accepts certificate handles from 1.973 on, and Kubernetes::REST::LWPIO
# and Kubernetes::REST::HTTPTinyIO hand it the X509 objects that
# IO::Socket::SSL::Utils::PEM_string2cert makes of an inline CA PEM.
requires 'IO::Socket::SSL', '1.973';
requires 'IO::K8s', '1.114';
# protect_argv, which Kubernetes::REST::CLI::Watch passes on import, first
# appeared in 4.000.
requires 'MooX::Options', '4.000';
requires 'Moo';
requires 'MooX::Cmd';
requires 'Types::Standard';
requires 'JSON::MaybeXS';
requires 'YAML::XS';
requires 'Path::Tiny';
requires 'Module::Runtime';
requires 'namespace::clean';
requires 'Throwable';

# Kubernetes::REST::HTTPTinyIO, the backend without the LWP tree. From 0.055 on
# HTTP::Tiny dies when a custom CA file is missing or unreadable; before, it
# fell back to the system bundle, so a mistyped ssl_ca_file went unnoticed.
# 0.056 is the first release checked in its source; core since perl 5.24.
recommends 'HTTP::Tiny', '0.056';
# Debug helper named in the POD of Kubernetes::REST::LWPIO, never loaded.
suggests 'LWP::ConsoleLogger';

on test => sub {
  # subtest without a plan of its own (perl 5.10 ships 0.72)
  requires 'Test::More', '0.98';
  requires 'Test::Exception';
  requires 'Test::Warn';
};
