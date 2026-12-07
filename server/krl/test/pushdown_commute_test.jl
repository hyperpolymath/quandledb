# SPDX-License-Identifier: MPL-2.0
# Copyright (c) 2026 Jonathan D.A. Jewell <j.d.a.jewell@open.ac.uk>

"""
Pushdown soundness: a provider that honours pushdown hints must return the
same rows as one that ignores them.

The evaluator re-applies every stage in memory, so a provider that ignores
its pushdown keywords gives the reference (pure in-memory) result. Pushdown
is an optimisation and may never change the answer.

`filter` does not commute with a row-limiting stage: `take n | filter p`
limits first and filters the survivors, whereas pushing `p` to storage
filters first. Only a filter that precedes every row-limiting stage may be
pushed.

Pure Julia + stdlib; no Skein, no network.
"""

using Test

include("../KRL.jl")
using .KRL: parse_krl, eval_krl_program, make_eval_context,
            DataProvider, SemProvider

# Honours the pushdown keywords, as the Skein-backed provider does.
struct PushingProvider <: DataProvider
    rows::Vector{Dict{String, Any}}
end

# Ignores every pushdown keyword: the in-memory reference.
struct ScanProvider <: DataProvider
    rows::Vector{Dict{String, Any}}
end

function KRL.fetch_all(p::PushingProvider; crossing_number = nothing, writhe = nothing,
                       genus = nothing, determinant = nothing, signature = nothing,
                       name_like = nothing, limit = nothing, kwargs...)
    out = copy(p.rows)
    isnothing(crossing_number) || filter!(r -> r["crossing_number"] == crossing_number, out)
    isnothing(writhe)          || filter!(r -> r["writhe"] == writhe, out)
    isnothing(genus)           || filter!(r -> r["genus"] == genus, out)
    isnothing(determinant)     || filter!(r -> r["determinant"] == determinant, out)
    isnothing(signature)       || filter!(r -> r["signature"] == signature, out)
    isnothing(name_like)       || filter!(r -> r["name"] == name_like, out)
    !isnothing(limit) && length(out) > limit && resize!(out, limit)
    out
end

function KRL.fetch_all(p::ScanProvider; limit = nothing, kwargs...)
    out = copy(p.rows)
    !isnothing(limit) && length(out) > limit && resize!(out, limit)
    out
end

struct NoSem <: SemProvider end

knots() = [
    Dict{String,Any}("name"=>"0_1", "crossing_number"=>0, "writhe"=>0,  "genus"=>0, "determinant"=>1, "signature"=>0),
    Dict{String,Any}("name"=>"3_1", "crossing_number"=>3, "writhe"=>3,  "genus"=>1, "determinant"=>3, "signature"=>-2),
    Dict{String,Any}("name"=>"4_1", "crossing_number"=>4, "writhe"=>0,  "genus"=>1, "determinant"=>5, "signature"=>0),
    Dict{String,Any}("name"=>"5_1", "crossing_number"=>5, "writhe"=>5,  "genus"=>2, "determinant"=>5, "signature"=>-4),
    Dict{String,Any}("name"=>"5_2", "crossing_number"=>5, "writhe"=>-1, "genus"=>1, "determinant"=>7, "signature"=>-2),
]

function run(src, provider)
    ctx = make_eval_context(provider, NoSem())
    eval_krl_program(parse_krl(src), ctx)
end

names(r) = [row["name"] for row in r.rows]

pushed(src)    = run(src, PushingProvider(knots()))
reference(src) = run(src, ScanProvider(knots()))

@testset "pushdown never changes the answer" begin

    @testset "the two orders really differ on this data (in-memory reference)" begin
        @test names(reference("from knots | take 2 | filter crossing_number == 5")) == String[]
        @test names(reference("from knots | filter crossing_number == 5 | take 2")) == ["5_1", "5_2"]
    end

    # Filter precedes every row-limiting stage: pushdown is sound and wanted.
    @testset "filter before limit: $src" for src in [
        "from knots | filter crossing_number == 5 | take 2",
        "from knots | filter crossing_number == 5 | take 1",
        "from knots | filter crossing_number == 5 | skip 1",
        "from knots | filter genus == 1 | take 2",
        "from knots | filter crossing_number == 5 | sort writhe | take 1",
        "from knots | sort writhe | filter crossing_number == 5 | take 1",
    ]
        p = pushed(src)
        @test names(p) == names(reference(src))
        @test p.pushdown_used
    end

    # A row-limiting stage precedes the filter: pushing it would filter first.
    @testset "limit before filter: $src" for src in [
        "from knots | take 2 | filter crossing_number == 5",
        "from knots | take 4 | filter crossing_number == 5",
        "from knots | skip 4 | filter crossing_number == 5",
        "from knots | skip 1 | filter genus == 1",
        "from knots | take 3 | filter writhe == 0",
        "from knots | sort writhe | take 2 | filter crossing_number == 5",
        "from knots | take 4 | filter crossing_number == 5 | take 1",
    ]
        p = pushed(src)
        @test names(p) == names(reference(src))
        @test !p.pushdown_used
    end
end

println("pushdown-commute-tests-ok")
