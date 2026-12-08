# SPDX-License-Identifier: MPL-2.0
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <j.d.a.jewell@open.ac.uk>
#
# The rank-based colouring count and the explicit enumeration must agree on
# every presentation.
#
# The two routines are independent: `_dihedral_colouring_count` computes
# `p^(g - rank)` from the relation matrix over Z_p, and
# `_enumerate_dihedral_colourings` tries every assignment. They used to
# disagree on a zero-generator presentation, where each took a hand-written
# special case. Neither has a special case now:
#
#   * a crossingless diagram presents the free quandle on one generator (its
#     one arc), so the unknot has `p` colourings by the general formula;
#   * the empty presentation (no generators) has exactly one colouring, the
#     empty map, by both routines.
#
# The statement "count == number of enumerated colourings, for every
# presentation and every prime p" is tested here on random presentations. It
# is not proved; PROOF-NEEDS.adoc records the obligation.
#
# Run: julia --project=server server/test_colouring_g0.jl

using Test
using Random
using KnotTheory

include(joinpath(@__DIR__, "quandle_semantic.jl"))
using .QuandleSemantic

const QS = QuandleSemantic

function random_presentation(rng, g::Int, r::Int)
    rels = [QuandleRelation(rand(rng, 1:g), rand(rng, 1:g), rand(rng, 1:g), rand(rng, Bool))
            for _ in 1:r]
    QuandlePresentation(g, rels)
end

@testset "count == enumeration on random presentations" begin
    rng = MersenneTwister(0x51a9d1e)
    trials = 0
    for p in (2, 3, 5, 7), g in 1:5, r in 0:6, _ in 1:6
        pres = random_presentation(rng, g, r)
        count = QS._dihedral_colouring_count(pres, p)
        colourings = QS._enumerate_dihedral_colourings(pres, p)
        ok = length(colourings) == count &&
             allunique(colourings) &&
             sum(QS._dihedral_image_histogram(pres, p)) == count
        ok || @info "counterexample" p pres count enumerated = length(colourings)
        @test ok
        trials += 1
    end
    @test trials == 4 * 5 * 7 * 6
end

@testset "empty presentation: one colouring, the empty map" begin
    empty_pres = QuandlePresentation(0, QuandleRelation[])
    @testset "Z_$p" for p in (2, 3, 5, 7)
        @test QS._dihedral_colouring_count(empty_pres, p) == 1
        @test QS._enumerate_dihedral_colourings(empty_pres, p) == [Int[]]
        # The histogram bins image sizes 1..p; the empty map has image size 0.
        @test sum(QS._dihedral_image_histogram(empty_pres, p)) == 0
    end
end

@testset "crossingless diagram presents the free quandle on one generator" begin
    pres = extract_presentation(unknot().pd)
    @test pres.generator_count == 1
    @test isempty(pres.relations)

    d = quandle_descriptor(unknot().pd)
    @test d.generator_count == 1
    @test d.relation_count == 0
    @test d.colouring_count_3 == 3
    @test d.colouring_count_5 == 5
    @test d.image_histogram_3 == [3, 0, 0]
    @test d.image_histogram_5 == [5, 0, 0, 0, 0]
    @test sum(d.image_histogram_3) == d.colouring_count_3
    @test sum(d.image_histogram_5) == d.colouring_count_5
end

@testset "unknot: crossingless and one-kink diagrams give the same colouring data" begin
    plain = quandle_descriptor(unknot().pd)
    kinked = quandle_descriptor(PlanarDiagram([Crossing((1, 2, 2, 1), 1)], [[1, 2]]))

    @test plain.generator_count == kinked.generator_count == 1
    @test plain.colouring_count_3 == kinked.colouring_count_3
    @test plain.colouring_count_5 == kinked.colouring_count_5
    @test plain.image_histogram_3 == kinked.image_histogram_3
    @test plain.image_histogram_5 == kinked.image_histogram_5
end

println("colouring-g0-tests-ok")
