---
title: "Style Guide"
description: "Naming and style conventions for Odin code in the repo, based on Odin's own naming and style convention"
weight: 40
tags: ["contributing", "design"]
path: general/guides
---

Style Guide for better code consistency, readability, and maintainability

> when not specified "rule of thumb" is to refer to [Odin's Naming & Style Convention](https://github.com/odin-lang/examples/wiki/Naming-and-style-convention)

## Naming
|                 | Case                                                     |
|-----------------|----------------------------------------------------------|
| Import Name     | snake_case (but prefer single word)                      |
| Types           | PascalCase_UnderscoreTolerant                            |
| Enums           | PascalCase_UnderscoreTolerant                            |
| Procedures      | snake_case(but may contain Types with unmodified casing) |
| Local Variables | snake_case                                               |
| Constants       | SCREAMING_SNAKE_CASE                                     |

Usual names order should be from abstract to concrete (animal_cat_jump), OOP example: bullet.explode -> bullet_explode, not explode_bullet (exceptions from rule still possible)
