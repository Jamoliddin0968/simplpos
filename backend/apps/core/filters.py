from rest_framework.filters import OrderingFilter


class AliasOrderingFilter(OrderingFilter):
    """OrderingFilter + `view.ordering_aliases`: API'dagi nomni bazadagi yo'lga moslaydi.

    Masalan: `ordering_aliases = {"stock_quantity": "stock__quantity"}` — `?ordering=-stock_quantity`
    `stock__quantity` bo'yicha kamayish tartibida saralaydi.
    """

    def get_ordering(self, request, queryset, view):
        ordering = super().get_ordering(request, queryset, view)
        aliases = getattr(view, "ordering_aliases", None)
        if not ordering or not aliases:
            return ordering
        result = []
        for term in ordering:
            desc = term.startswith("-")
            name = term.lstrip("-")
            result.append(("-" if desc else "") + aliases.get(name, name))
        return result
