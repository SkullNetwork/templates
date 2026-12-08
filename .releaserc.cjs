/** @type {(type: string) => string[]} */
function caseVariants(type) {
	return [type, type[0].toUpperCase() + type.slice(1), type.toUpperCase()];
}

/** @type {(types: string[], release: string) => { type: string; release: string }[]} */
function releaseRulesForTypes(types, release) {
	return types.flatMap((type) =>
		caseVariants(type).map((variant) => ({ type: variant, release }))
	);
}

/** Normaliza tipos para agrupar en el changelog (feature → feat, Feat → feat). */
function normalizeCommitType(type) {
	const normalized = type.toLowerCase();
	return normalized === 'feature' ? 'feat' : normalized;
}

const RELEASE_NOTE_TYPES = [
	{ type: 'feat', section: 'Features' },
	{ type: 'fix', section: 'Bug Fixes' },
	{ type: 'perf', section: 'Performance Improvements' },
	{ type: 'revert', section: 'Reverts' },
];

/** @type {import('semantic-release').GlobalConfig} */
module.exports = {
	branches: ['main'],
	plugins: [
		[
			'@semantic-release/commit-analyzer',
			{
				preset: 'conventionalcommits',
				parserOpts: {
					headerPattern: /^([a-zA-Z]+)(?:\(([\w$@.*-]*)\))?!?: (.*)$/,
					headerCorrespondence: ['type', 'scope', 'subject'],
				},
				releaseRules: [
					...releaseRulesForTypes(['feat', 'feature'], 'minor'),
					...releaseRulesForTypes(['fix'], 'patch'),
					...releaseRulesForTypes(['perf'], 'patch'),
				],
			},
		],
		[
			'@semantic-release/release-notes-generator',
			{
				preset: 'conventionalcommits',
				presetConfig: {
					types: RELEASE_NOTE_TYPES,
				},
				writerOpts: {
					transform(commit) {
						if (!commit.type) {
							// Ignora merges y commits que no siguen conventional commits
							return false;
						}

						const normalizedType = normalizeCommitType(commit.type);
						const allowed = RELEASE_NOTE_TYPES.some((t) => t.type === normalizedType);
						if (!allowed) {
							// Evita que aparezcan "chore", "docs", "ci", etc. en las notas
							return false;
						}

						return {
							...commit,
							type: normalizedType,
						};
					},
				},
			},
		],
		[
			'@semantic-release/changelog',
			{
				changelogFile: 'CHANGELOG.md',
			},
		],
		'@semantic-release/github',
		[
			'@semantic-release/git',
			{
				assets: ['CHANGELOG.md', 'package.json'],
				message:
					'chore(release): ${nextRelease.version} [skip ci]\n\n${nextRelease.notes}',
			},
		],
	],
};
