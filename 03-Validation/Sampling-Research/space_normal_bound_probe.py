#!/usr/bin/env python3
"""Numerically cross-check the proposed Space triangle normal-angle bound.

This diagnostic samples quadratic graph surfaces over small parameter triangles.
The theorem assumptions are represented by exact constant Hessian norm and the
graph Jacobian lower bound sigma_min >= 1. The sampled barycentric lattice is
only a falsification aid; it is not a proof of the continuous inequality.
Requires NumPy.
"""

from __future__ import annotations

import math
import sys

import numpy as np


def run(seed: int = 292, cases: int = 300) -> tuple[int, float, float, float, str | None]:
    rng = np.random.default_rng(seed)
    checked = 0
    max_actual = 0.0
    max_bound = 0.0
    max_ratio = 0.0

    for case in range(cases):
        # S(u,v)=(u,v,a*u²+b*v²+c*u*v) has constant Hessian and is regular
        # everywhere because its first two coordinates are the identity map.
        a, b, c = rng.uniform(-4, 4, size=3)
        hessian = np.array([[2 * a, c], [c, 2 * b]], dtype=float)
        hessian_norm = float(np.linalg.norm(hessian, 2))
        center = rng.uniform(-0.5, 0.5, size=2)
        scale = 10 ** rng.uniform(-3.2, -1.2)
        vertices = center + scale * rng.normal(size=(3, 2))

        edge_matrix = np.column_stack((vertices[1] - vertices[0], vertices[2] - vertices[0]))
        determinant = float(np.linalg.det(edge_matrix))
        if abs(determinant) < 1e-8 * scale * scale:
            continue

        inverse = np.linalg.inv(edge_matrix)
        gradient_1, gradient_2 = inverse[0], inverse[1]
        gradient_0 = -gradient_1 - gradient_2
        diameter = max(
            float(np.linalg.norm(vertices[i] - vertices[j]))
            for i in range(3)
            for j in range(i)
        )
        shape_factor = diameter * sum(
            float(np.linalg.norm(gradient))
            for gradient in (gradient_0, gradient_1, gradient_2)
        )
        delta = hessian_norm * diameter * shape_factor / 2

        # For a graph Jacobian [I; grad(f)], sigma_min >= 1. Its operator
        # norm is convex, so the maximum over a triangle is bounded at vertices.
        jacobian_norm = 0.0
        for u, v in vertices:
            gradient = np.array([2 * a * u + c * v, 2 * b * v + c * u])
            jacobian = np.vstack((np.eye(2), gradient))
            jacobian_norm = max(jacobian_norm, float(np.linalg.norm(jacobian, 2)))

        eta = 2 * jacobian_norm * delta + delta * delta
        area_lower_bound = 1.0  # sigma_K², with sigma_K >= 1
        if not (delta < 1 and eta < area_lower_bound / 2):
            continue

        bound = 2 * math.asin(
            eta / (2 * math.sqrt(area_lower_bound * (area_lower_bound - eta)))
        )

        def height(point: np.ndarray) -> float:
            u, v = point
            return float(a * u * u + b * v * v + c * u * v)

        heights = np.array([height(point) for point in vertices])
        affine_gradient = np.linalg.solve(edge_matrix.T, heights[1:] - heights[0])
        triangle_normal = np.array([-affine_gradient[0], -affine_gradient[1], 1.0])
        triangle_normal /= np.linalg.norm(triangle_normal)

        actual = 0.0
        for i in range(17):
            for j in range(17 - i):
                lambda_1, lambda_2 = i / 16, j / 16
                point = (
                    vertices[0] * (1 - lambda_1 - lambda_2)
                    + vertices[1] * lambda_1
                    + vertices[2] * lambda_2
                )
                u, v = point
                gradient = np.array([2 * a * u + c * v, 2 * b * v + c * u])
                exact_normal = np.array([-gradient[0], -gradient[1], 1.0])
                exact_normal /= np.linalg.norm(exact_normal)
                cosine = float(np.clip(np.dot(exact_normal, triangle_normal), -1, 1))
                actual = max(actual, math.acos(cosine))

        checked += 1
        max_actual = max(max_actual, actual)
        max_bound = max(max_bound, bound)
        max_ratio = max(max_ratio, actual / bound if bound else 0.0)
        if actual > bound + 2e-9:
            return checked, max_actual, max_bound, max_ratio, (
                f"case={case} actual={actual:.17g} bound={bound:.17g} "
                f"delta={delta:.17g} eta={eta:.17g}"
            )

    return checked, max_actual, max_bound, max_ratio, None


if __name__ == "__main__":
    checked, max_actual, max_bound, max_ratio, failure = run()
    print(
        "QUADRATIC_GRAPH_NORMAL_BOUND "
        f"cases=300 checked={checked} failed={failure is not None} "
        f"max_actual_rad={max_actual:.12g} max_bound_rad={max_bound:.12g} "
        f"max_actual_to_bound={max_ratio:.12g}"
    )
    if failure:
        print(f"FAIL {failure}")
        sys.exit(1)
