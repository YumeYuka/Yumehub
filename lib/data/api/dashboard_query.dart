// Keep the selection set in sync with Moe's DashboardFeedQuery.
const dashboardQuery = r'''
query Feed($first: Int = 25 , $after: String = null ) {
  viewer {
    __typename id dashboard {
      feed {
        filters {
          isEnabled filterGroup
        } items(first: $first, after: $after, itemTypes: [CREATED_DISCUSSION_FEED_ITEM,CREATED_REPOSITORY_FEED_ITEM,FOLLOWED_USER_FEED_ITEM,FOLLOW_RECOMMENDATION_FEED_ITEM,FORKED_REPOSITORY_FEED_ITEM,MERGED_PULL_REQUEST_FEED_ITEM,PUBLISHED_RELEASE_FEED_ITEM,REPOSITORY_RECOMMENDATION_FEED_ITEM,STARRED_REPOSITORY_FEED_ITEM]) {
          pageInfo {
            endCursor hasNextPage hasPreviousPage
          } nodes {
            __typename ...CreatedDiscussionFeedItemFragment ...CreatedRepositoryFeedItemFragment ...FollowRecommendationFeedItemFragment ...FollowedUserFeedItemFragment ...ForkedRepositoryFeedItemFragment ...MergedPullRequestFeedItemFragment ...PublishedReleaseFeedItemFragment ...RepositoryRecommendationFeedItemFragment ...StarredRepositoryFeedItemFragment
          }
        }
      } id __typename
    }
  } id __typename
}

fragment NodeIdFragment on Node {
  id __typename
}

fragment avatarFragment on Actor {
  __typename ...NodeIdFragment avatarUrl
}

fragment actorFields on Actor {
  __typename login url ...avatarFragment ...NodeIdFragment ... on User {
    id name
  }
}

fragment RepositoryFeedHeader on Repository {
  id name url owner {
    __typename id login url ...avatarFragment ... on User {
      __typename id name
    } ... on Organization {
      __typename id name
    }
  } usesCustomOpenGraphImage openGraphImageUrl __typename
}

fragment DiscussionFeedFragment on Discussion {
  __typename id url title author {
    __typename login avatarUrl
  } bodyText number repository {
    __typename ...RepositoryFeedHeader id
  }
}

fragment CreatedDiscussionFeedItemFragmentNoRelatedItems on CreatedDiscussionFeedItem {
  actor {
    __typename ...actorFields id
  } createdAt dismissable identifier previewImageUrl discussion {
    __typename ...DiscussionFeedFragment id
  }
}

fragment RepositoryStarsFragment on Repository {
  __typename id stargazerCount viewerHasStarred
}

fragment RepositoryFeedFragment on Repository {
  __typename id contributorsCount description primaryLanguage {
    color name id __typename
  } ...RepositoryStarsFragment ...RepositoryFeedHeader
}

fragment CreatedRepositoryFeedItemFragmentNoRelatedItems on CreatedRepositoryFeedItem {
  actor {
    __typename ...actorFields id
  } createdAt dismissable identifier repository {
    __typename ...RepositoryFeedFragment id
  }
}

fragment RecommendedUserFeedFragment on User {
  __typename id name login url bio repositories(ownerAffiliations: [OWNER]) {
    totalCount
  } followers {
    totalCount
  } viewerIsFollowing ...avatarFragment
}

fragment RecommendedOrganisationFeedFragment on Organization {
  __typename id name login url description viewerIsFollowing ...avatarFragment
}

fragment FollowRecommendationFeedItemFragmentNoRelatedItems on FollowRecommendationFeedItem {
  __typename createdAt dismissable identifier reason followee {
    __typename ...RecommendedUserFeedFragment ...RecommendedOrganisationFeedFragment
  }
}

fragment UserFeedFragment on User {
  __typename id login url ...avatarFragment
}

fragment FollowedUserFeedItemFragmentNoRelatedItems on FollowedUserFeedItem {
  __typename createdAt dismissable identifier followee {
    __typename ...RecommendedUserFeedFragment ...RecommendedOrganisationFeedFragment
  } follower {
    __typename ...UserFeedFragment id
  }
}

fragment ForkedRepositoryFeedItemFragmentNoRelatedItems on ForkedRepositoryFeedItem {
  actor {
    __typename ...actorFields id
  } createdAt dismissable identifier repository {
    __typename ...RepositoryFeedFragment id
  }
}

fragment PullRequestFeedFragment on PullRequest {
  __typename id url title author {
    __typename login avatarUrl
  } bodyText state isDraft number repository {
    __typename ...RepositoryFeedHeader id
  }
}

fragment MergedPullRequestFeedItemFragmentNoRelatedItems on MergedPullRequestFeedItem {
  actor {
    __typename ...actorFields id
  } createdAt dismissable identifier pullRequest {
    __typename ...PullRequestFeedFragment id
  }
}

fragment ReleaseFeedFragment on Release {
  __typename id url name shortDescriptionHTML tagName repository {
    __typename ...RepositoryFeedHeader id
  } discussion {
    id url __typename
  }
}

fragment PublishedReleaseFeedItemFragmentNoRelatedItems on PublishedReleaseFeedItem {
  actor {
    __typename ...actorFields id
  } createdAt dismissable identifier release {
    __typename ...ReleaseFeedFragment id
  }
}

fragment RepositoryRecommendationFeedItemFragmentNoRelatedItems on RepositoryRecommendationFeedItem {
  createdAt dismissable identifier reason repository {
    __typename ...RepositoryFeedFragment id
  }
}

fragment StarredRepositoryFeedItemFragmentNoRelatedItems on StarredRepositoryFeedItem {
  actor {
    __typename ...actorFields id
  } createdAt dismissable identifier repository {
    __typename ...RepositoryFeedFragment id
  }
}

fragment FeedItemsNoRelatedItems on FeedItem {
  __typename ...CreatedDiscussionFeedItemFragmentNoRelatedItems ...CreatedRepositoryFeedItemFragmentNoRelatedItems ...FollowRecommendationFeedItemFragmentNoRelatedItems ...FollowedUserFeedItemFragmentNoRelatedItems ...ForkedRepositoryFeedItemFragmentNoRelatedItems ...MergedPullRequestFeedItemFragmentNoRelatedItems ...PublishedReleaseFeedItemFragmentNoRelatedItems ...RepositoryRecommendationFeedItemFragmentNoRelatedItems ...StarredRepositoryFeedItemFragmentNoRelatedItems
}

fragment CreatedDiscussionFeedItemFragment on CreatedDiscussionFeedItem {
  __typename ...CreatedDiscussionFeedItemFragmentNoRelatedItems relatedItems {
    __typename ...FeedItemsNoRelatedItems
  }
}

fragment CreatedRepositoryFeedItemFragment on CreatedRepositoryFeedItem {
  __typename ...CreatedRepositoryFeedItemFragmentNoRelatedItems relatedItems {
    __typename ...FeedItemsNoRelatedItems
  }
}

fragment FollowRecommendationFeedItemFragment on FollowRecommendationFeedItem {
  __typename ...FollowRecommendationFeedItemFragmentNoRelatedItems relatedItems {
    __typename ...FeedItemsNoRelatedItems
  }
}

fragment FollowedUserFeedItemFragment on FollowedUserFeedItem {
  __typename ...FollowedUserFeedItemFragmentNoRelatedItems relatedItems {
    __typename ...FeedItemsNoRelatedItems
  }
}

fragment ForkedRepositoryFeedItemFragment on ForkedRepositoryFeedItem {
  __typename ...ForkedRepositoryFeedItemFragmentNoRelatedItems relatedItems {
    __typename ...FeedItemsNoRelatedItems
  }
}

fragment MergedPullRequestFeedItemFragment on MergedPullRequestFeedItem {
  __typename ...MergedPullRequestFeedItemFragmentNoRelatedItems relatedItems {
    __typename ...FeedItemsNoRelatedItems
  }
}

fragment PublishedReleaseFeedItemFragment on PublishedReleaseFeedItem {
  __typename ...PublishedReleaseFeedItemFragmentNoRelatedItems relatedItems {
    __typename ...FeedItemsNoRelatedItems
  }
}

fragment RepositoryRecommendationFeedItemFragment on RepositoryRecommendationFeedItem {
  __typename ...RepositoryRecommendationFeedItemFragmentNoRelatedItems relatedItems {
    __typename ...FeedItemsNoRelatedItems
  }
}

fragment StarredRepositoryFeedItemFragment on StarredRepositoryFeedItem {
  __typename ...StarredRepositoryFeedItemFragmentNoRelatedItems relatedItems {
    __typename ...FeedItemsNoRelatedItems
  }
}
''';
