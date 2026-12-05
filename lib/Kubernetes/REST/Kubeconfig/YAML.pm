package Kubernetes::REST::Kubeconfig::YAML;
our $VERSION = '1.114';
# ABSTRACT: The YAML reader for kubeconfig files and exec credential output
use strict;
use warnings;
use Encode ();
use YAML::PP;
use YAML::PP::Schema;

# Shared by Kubernetes::REST::Kubeconfig and Kubernetes::REST::AuthExec (k88):
# both read a client-go configuration format, both used to go through
# libyaml, and both must keep every plain scalar the text that was written.
# YAML::PP's default schema would not: an unquoted 1.0 comes back as "1",
# 0644 as "644", and an account id like 012345678901 in an exec plugin's args
# or env as 12345678901. So only true and false resolve to booleans and ~,
# null and an empty value to undef - what libyaml resolved. The YAML 1.1
# boolean forms (no, off, ...) are left to the caller, field by field: made
# schema-wide they would turn every string "no" or "on" into a boolean.

sub parser {
    my ($self) = @_;
    my $schema = YAML::PP::Schema->new( boolean => 'perl' );
    $schema->add_resolver(
        tag   => 'tag:yaml.org,2002:null',
        match => [ equals => $_ => undef ],
    ) for '', '~', 'null';
    $schema->add_resolver(
        tag   => 'tag:yaml.org,2002:bool',
        match => [ equals => true => $schema->true ],
    );
    $schema->add_resolver(
        tag   => 'tag:yaml.org,2002:bool',
        match => [ equals => false => $schema->false ],
    );
    $schema->load_subschemas('Failsafe');
    # A repeated key keeps its last value, as libyaml and go-yaml v2 (under
    # client-go's non-strict decode) keep it, instead of being refused.
    return YAML::PP->new( schema => $schema, duplicate_keys => 1 );
}

# The first YAML document in $bytes - the one client-go reads: go-yaml v2's
# Unmarshal decodes the first document and never looks at the rest. The
# bytes are decoded as UTF-8, strictly, and a byte order mark is dropped.
# Returns undef and the document (undef for an empty one), or the reason it
# could not be read, for the caller's own croak: 'is not UTF-8' or 'is not
# valid YAML' with the line and column. Never the text there - in a
# kubeconfig or a credential it can be a token or a key - which is why
# YAML::PP's own message is not passed on: it quotes the offending line.
sub first_document {
    my ($self, $bytes) = @_;
    my $text = eval { Encode::decode( 'UTF-8', $bytes, Encode::FB_CROAK | Encode::LEAVE_SRC ) };
    return 'is not UTF-8' unless defined $text;
    $text =~ s/\A\x{FEFF}//;

    my @docs;
    return ( undef, $docs[0] ) if eval { @docs = $self->parser->load_string($text); 1 };

    my ( $line )   = "$@" =~ /^Line\s*:\s*(\d+)/m;
    my ( $column ) = "$@" =~ /^Column\s*:\s*(\d+)/m;
    return 'is not valid YAML'
        .( defined $line ? ' at line '.$line.( defined $column ? ', column '.$column : '' ) : '' );
}

1;
