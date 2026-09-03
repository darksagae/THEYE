import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/movie_box_database.dart';
import '../models/models.dart';
import '../widgets/poster_card.dart';
import 'detail_screen.dart';
import '../widgets/back_shortcut.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  List<MediaTitle> _results = const [];
  String _query = '';

  Future<void> _search(String q) async {
    final results = await MovieBoxDatabase.instance.search(q);
    if (!mounted) return;
    setState(() {
      _query = q;
      _results = results;
    });
  }

  @override
  Widget build(BuildContext context) {
    return BackShortcut(
      child: Scaffold(
        backgroundColor: GlassLiquidTheme.currentBackground,
        body: Container(
          decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
          child: SafeArea(
            child: GlassScreen(
              header: const GlassHeader(
                icon: Icons.search,
                title: 'Search',
                leading: BackChip(),
              ),
              search: GlassSearchBar(
                hintText: 'Search the catalogue',
                onChanged: _search,
                autofocus: true,
              ),
              child: _results.isEmpty
                  ? GlassEmptyState(
                      icon: Icons.search_off,
                      title: _query.isEmpty
                          ? 'Search your catalogue'
                          : 'Nothing matching "$_query"',
                      subtitle: _query.isEmpty
                          ? 'Start typing to find a title'
                          : null,
                    )
                  : GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 190,
                            childAspectRatio: 0.56,
                            mainAxisSpacing: GlassLiquidTheme.spacingMedium,
                          ),
                      itemCount: _results.length,
                      itemBuilder: (context, i) => PosterCard(
                        title: _results[i],
                        autofocus: i == 0,
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => DetailScreen(title: _results[i]),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
