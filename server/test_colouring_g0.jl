# SPDX-License-Identifier: MPL-2.0
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <j.d.a.jewell@open.ac.uk>
#
# Zero-generator colourings: the rank-based count and the explicit
# enumeration must agree.
#
# A crossingless diagram has no crossings, so `extract_presentation` gives it
# zero generators. The count routine answers `modulus` for that case (the
# unknot's one arc takes any colour). The enumeration must list the same
# colourings, and the image histogram must sum to the same number.
#
# The KT-11 property `sum(histogram) == colouring count` was only checked on
# knots with crossings; this file checks it where the two routines take
# their special-case branches.
#
# Run: julia --project=server server/test_colouring_g0.jl

using Test
using KnotTheory

include(joinpath(@__DIR__, "quandle_semantic.jl"))
using .QuandleSemantic

const QS = QuandleSemantic

@testset "g = 0: count, enumeration and histogram agree" begin
    empty_pres = QuandlePresentation(0, QuandleRelation[])

    @testset "Z_$m" for m in (3, 5, 7)
        count = QS._dihedral_colouring_count(empty_pres, m)
        colourings = QS._enumerate_dihedral_colourings(empty_pres, m)
        hist = QS._dihedral_image_histogram(empty_pres, m)

        @test count == m
        @test length(colourings) == count
        @test allunique(colourings)
        @test sum(hist) == count
        # Every colouring of one arc uses exactly one colour.
        @test hist[1] == count
    end
end

@testset "unknot descriptor: histogram sums to colouring count" begin
    d = quandle_descriptor(unknot().pd)
    @test d.generator_count == 0
    @test sum(d.image_histogram_3) == d.colouring_count_3
    @test sum(d.image_histogram_5) == d.colouring_count_5
end

@testset "unknot: crossingless and one-kink diagrams give the same colouring data" begin
    plain = quandle_descriptor(unknot().pd)
    kinked = quandle_descriptor(PlanarDiagram([Crossing((1, 2, 2, 1), 1)], [[1, 2]]))

    @test kinked.generator_count >= 1
    @test plain.colouring_count_3 == kinked.colouring_count_3
    @test plain.colouring_count_5 == kinked.colouring_count_5
    @test plain.image_histogram_3 == kinked.image_histogram_3
    @test plain.image_histogram_5 == kinked.image_histogram_5
end

println("colouring-g0-tests-ok")
