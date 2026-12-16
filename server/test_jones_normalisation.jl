# SPDX-License-Identifier: MPL-2.0
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <j.d.a.jewell@open.ac.uk>
#
# The descriptor's `jones_polynomial` is the Jones polynomial, normalised by
# the diagram's writhe, not the bare Kauffman bracket.
#
# Part 1 pins exact values on diagrams whose crossing signs agree with their
# arcs, and checks invariance under a Reidemeister I move, which the bare
# bracket does not have.
#
# Part 2 records defects in KnotTheory.jl (found at 58a904d, unchanged at
# d6d7369) as `@test_broken`. Each states a property that must hold and does
# not. When upstream is fixed the test reports "Unexpected Pass" and this file
# fails, which is the signal to turn it into an ordinary assertion and to
# re-index stored keys.
#
# Exponents are in quarter powers of t: "4:1,12:1,16:-1" is t + t^3 - t^4.

using Test
using KnotTheory

include(joinpath(@__DIR__, "quandle_semantic.jl"))
using .QuandleSemantic

jones(pd) = quandle_descriptor(pd).jones_polynomial
pd_of(cs...) = PlanarDiagram([Crossing(a, s) for (a, s) in cs], Vector{Vector{Int}}())
nonzero(d) = filter(p -> p.second != 0, d)
mirrored(d) = Dict(-k => v for (k, v) in d)
bracket(pd) = nonzero(KnotTheory.jones_polynomial(pd))   # wr = 0: Kauffman bracket

# Sign read from the arcs alone, for a PD labelled consecutively along the
# knot: X[a,b,c,d] with a the incoming under arc, listed counter-clockwise.
# Over strand d -> b is positive, b -> d is negative.
function arc_sign(c, arc_count)
    _, b, _, d = c.arcs
    mod(b - d, arc_count) == 1 ? 1 : (mod(d - b, arc_count) == 1 ? -1 : 0)
end
signs_match_arcs(pd) = all(c.sign == arc_sign(c, 2 * length(pd.crossings)) for c in pd.crossings)

const RIGHT_TREFOIL = "4:1,12:1,16:-1"                       # t + t^3 - t^4
const FIGURE_EIGHT = "-8:1,-4:-1,0:1,4:-1,8:1"               # t^-2 - t^-1 + 1 - t + t^2
const RIGHT_CINQUEFOIL = "8:1,16:1,20:-1,24:1,28:-1"         # t^2 + t^4 - t^5 + t^6 - t^7

@testset "Jones is normalised by the writhe" begin
    @testset "exact values on sign-consistent diagrams" begin
        # All-positive braid closure: the generic path, positive generators only.
        @test jones(from_braid_word("s1.s1.s1.s1.s1").pd) == RIGHT_CINQUEFOIL
        # Writhe 0 and amphichiral, so the value survives the sign defect
        # recorded for figure_eight() below.
        @test jones(figure_eight().pd) == FIGURE_EIGHT
        # Three positive crossings left after the cancelling pair is removed.
        @test jones(r2_simplify(from_braid_word("s1.S1.s1.s1.s1").pd)) == RIGHT_TREFOIL
    end

    @testset "one-crossing diagrams of the unknot" begin
        positive_kink = pd_of(((1, 1, 2, 2), 1))
        negative_kink = pd_of(((1, 2, 2, 1), -1))
        @test jones(positive_kink) == "0:1"
        @test jones(negative_kink) == "0:1"
        # The bare bracket is not 1 on either, so this is the normalisation at work.
        @test bracket(positive_kink) != Dict(0 => 1)
        @test bracket(negative_kink) != Dict(0 => 1)
    end

    @testset "Reidemeister I on the figure-eight" begin
        base = figure_eight().pd
        # Arc 8 enters crossing 2 as its under arc. Cut it there, call the far
        # piece 9, and join 8 to 9 through a one-crossing loop on arc 10.
        cut = [i == 2 ? Crossing((9, c.arcs[2], c.arcs[3], c.arcs[4]), c.sign) : c
               for (i, c) in enumerate(base.crossings)]
        @test base.crossings[2].arcs[1] == 8
        with_positive = PlanarDiagram([cut..., Crossing((8, 9, 10, 10), 1)], base.components)
        with_negative = PlanarDiagram([cut..., Crossing((10, 8, 9, 10), -1)], base.components)
        @test jones(with_positive) == FIGURE_EIGHT
        @test jones(with_negative) == FIGURE_EIGHT
        @test bracket(with_positive) != bracket(base)
        @test bracket(with_negative) != bracket(base)
    end
end

@testset "KnotTheory defects (broken until fixed upstream)" begin
    @testset "named knots: stored signs contradict the arcs" begin
        # trefoil() and cinquefoil() are the left-handed knots by their arcs,
        # with every crossing stored as +1. figure_eight() has all four signs
        # opposite to its arcs.
        @test_broken signs_match_arcs(trefoil().pd)
        @test_broken signs_match_arcs(cinquefoil().pd)
        @test_broken signs_match_arcs(figure_eight().pd)
        @test_broken jones(trefoil().pd) in (RIGHT_TREFOIL, "-16:-1,-12:1,-4:1")
        # from_braid_word("s1.s1.s1") returns that same PD, not the closure.
        @test_broken jones(from_braid_word("s1.s1.s1").pd) == RIGHT_TREFOIL
    end

    @testset "from_braid_word: negative generators" begin
        positive = from_braid_word("s1.s1.s1.s1.s1").pd
        negative = from_braid_word("S1.S1.S1.S1.S1").pd
        # The closure of the inverse word is the mirror image.
        @test_broken bracket(negative) == mirrored(bracket(positive))
        # The bracket is invariant under Reidemeister II.
        inflated = from_braid_word("s1.S1.s1.s1.s1").pd
        @test_broken bracket(inflated) == bracket(r2_simplify(inflated))
        @test_broken jones(inflated) == RIGHT_TREFOIL
    end

    @testset "homfly_polynomial" begin
        # P(1, z) is the Conway polynomial.
        for pd in (figure_eight().pd, from_braid_word("s1.s1.s1.s1.s1").pd)
            at_one = Dict{Int, Int}()
            for ((_, z), v) in KnotTheory.homfly_polynomial(pd)
                at_one[z] = get(at_one, z, 0) + v
            end
            @test_broken nonzero(at_one) == nonzero(KnotTheory.conway_polynomial(pd))
        end
        # HOMFLY separates the cinquefoil from its mirror image; here the two
        # diagrams also have equal arcs (see above), so this is doubly broken.
        @test_broken KnotTheory.homfly_polynomial(from_braid_word("s1.s1.s1.s1.s1").pd) !=
                     KnotTheory.homfly_polynomial(from_braid_word("S1.S1.S1.S1.S1").pd)
    end
end

println("jones-normalisation-tests-ok")
