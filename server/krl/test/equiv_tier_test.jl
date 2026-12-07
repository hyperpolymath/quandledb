# SPDX-License-Identifier: MPL-2.0
# Copyright (c) 2026 Jonathan D.A. Jewell <j.d.a.jewell@open.ac.uk>

"""
`find_equivalent` reports which tier each candidate came from.

The semantic provider may return three buckets:

  same_encoding — the row stores the same canonical diagram encoding
  strong        — same canonical quandle presentation
  weak          — same quandle key

`same_encoding` is optional in the provider contract. A row can be in it
without being in `weak` (its presentation could not be extracted, so it has
no quandle key in common with the target); such a row must still be a
candidate. A provider that returns only `strong` and `weak` must keep
working.

Pure Julia + stdlib; no Skein, no network.
"""

using Test

include("../KRL.jl")
using .KRL: parse_krl, eval_krl_program, make_eval_context,
            DataProvider, SemProvider

struct Rows <: DataProvider
    names::Vector{String}
end
KRL.fetch_all(p::Rows; kwargs...) = [Dict{String,Any}("name" => n) for n in p.names]

struct Buckets <: SemProvider
    buckets::NamedTuple
end
KRL.equiv_buckets(p::Buckets, name::String) = p.buckets

const NAMES = ["target", "twin", "broken", "other_diagram", "key_only", "unrelated"]

function tiers(buckets)
    ctx = make_eval_context(Rows(NAMES), Buckets(buckets))
    r = eval_krl_program(parse_krl("""from knots | find_equivalent "target" via [jones_polynomial]"""), ctx)
    Dict(row["name"] => row["_equiv_tier"] for row in r.rows)
end

@testset "find_equivalent tiers" begin

    @testset "three-bucket provider" begin
        t = tiers((same_encoding = ["broken", "target", "twin"],
                   strong        = ["other_diagram", "target", "twin"],
                   weak          = ["key_only", "other_diagram", "target", "twin"]))
        @test t["target"] == "same_encoding"
        @test t["twin"] == "same_encoding"
        # Same diagram, extraction failed: in no key bucket, still a candidate.
        @test t["broken"] == "same_encoding"
        @test t["other_diagram"] == "strong"
        @test t["key_only"] == "weak"
        @test !haskey(t, "unrelated")
    end

    @testset "two-bucket provider still works" begin
        t = tiers((strong = ["target", "twin"],
                   weak   = ["key_only", "target", "twin"]))
        @test t["target"] == "strong"
        @test t["twin"] == "strong"
        @test t["key_only"] == "weak"
        @test !haskey(t, "broken")
        @test !haskey(t, "unrelated")
    end
end

println("equiv-tier-tests-ok")
