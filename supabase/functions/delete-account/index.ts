import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const PROFILE_PHOTOS_BUCKET = 'profile-photos';
const STORAGE_REMOVE_BATCH_SIZE = 100;

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      'Content-Type': 'application/json',
    },
  });
}

/**
 * Recursively lists every object path inside `<userId>/...` using the
 * official Supabase Storage API, handling nested folders and pagination.
 */
async function listUserStoragePaths(
  adminClient: ReturnType<typeof createClient>,
  bucket: string,
  userId: string,
  prefix: string,
): Promise<string[]> {
  const collected: string[] = [];
  let offset = 0;
  const pageSize = 100;

  while (true) {
    const { data, error } = await adminClient.storage
      .from(bucket)
      .list(prefix, {
        limit: pageSize,
        offset,
        sortBy: { column: 'name', order: 'asc' },
      });

    if (error) {
      throw new Error(
        `Unable to list storage objects at "${prefix}": ${error.message}`,
      );
    }

    const items = data ?? [];
    for (const item of items) {
      const name = item.name?.trim();
      if (!name || name === '.emptyFolderPlaceholder') continue;

      const fullPath = `${prefix}/${name}`;
      // Enforce strict user folder isolation before collecting or recursing.
      if (fullPath !== userId && !fullPath.startsWith(`${userId}/`)) {
        continue;
      }

      const isFolder = item.id === null && item.metadata === null;
      if (isFolder) {
        const nested = await listUserStoragePaths(
          adminClient,
          bucket,
          userId,
          fullPath,
        );
        collected.push(...nested);
      } else {
        collected.push(fullPath);
      }
    }

    if (items.length < pageSize) {
      break;
    }
    offset += pageSize;
  }

  return collected;
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed. Use POST.' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL')?.trim() ?? '';
  const supabaseAnonKey =
    Deno.env.get('SUPABASE_ANON_KEY')?.trim() ??
    Deno.env.get('SUPABASE_PUBLISHABLE_KEY')?.trim() ??
    '';
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')?.trim() ?? '';

  if (!supabaseUrl || !supabaseAnonKey || !serviceRoleKey) {
    return jsonResponse(
      {
        error:
          'Server configuration error: missing required Supabase environment variables.',
      },
      500,
    );
  }

  const authHeader = req.headers.get('Authorization') ?? '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    return jsonResponse(
      { error: 'Missing Authorization bearer token.' },
      401,
    );
  }

  // 1. Authenticate caller JWT and verify user ID server-side.
  const userClient = createClient(supabaseUrl, supabaseAnonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const {
    data: { user },
    error: authError,
  } = await userClient.auth.getUser(token);

  if (authError || !user?.id) {
    return jsonResponse(
      {
        error: authError?.message ?? 'Invalid or expired user session.',
      },
      401,
    );
  }

  const userId = user.id;

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // 2. Delete all user-owned Storage objects via the official Storage API.
  // Abort if Storage deletion fails so partial deletion never deletes the Auth user.
  let deletedStorageCount = 0;
  try {
    const userPaths = await listUserStoragePaths(
      adminClient,
      PROFILE_PHOTOS_BUCKET,
      userId,
      userId,
    );

    for (let i = 0; i < userPaths.length; i += STORAGE_REMOVE_BATCH_SIZE) {
      const batch = userPaths
        .slice(i, i + STORAGE_REMOVE_BATCH_SIZE)
        .filter((p) => p.startsWith(`${userId}/`));
      if (batch.length === 0) continue;

      const { error: removeError } = await adminClient.storage
        .from(PROFILE_PHOTOS_BUCKET)
        .remove(batch);

      if (removeError) {
        throw new Error(removeError.message);
      }
      deletedStorageCount += batch.length;
    }
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    return jsonResponse(
      {
        error: `Failed to delete user storage files: ${message}`,
        code: 'STORAGE_DELETE_FAILED',
      },
      500,
    );
  }

  // 3. Delete user-owned database rows in child-to-parent order (FK-safe).
  const tablesInDeleteOrder = [
    'borrowed_repayments',
    'money_to_receive_repayments',
    'borrowed_money',
    'money_to_receive',
    'transactions',
    'recurring_transactions',
    'tasks',
    'budgets',
    'savings_goals',
    'reminders',
    'migration_logs',
    'wallets',
    'profiles',
  ];

  for (const table of tablesInDeleteOrder) {
    const { error: dbError } = await adminClient
      .from(table)
      .delete()
      .eq('user_id', userId);

    if (dbError) {
      return jsonResponse(
        {
          error: `Failed to delete user records from ${table}: ${dbError.message}`,
          code: 'DATABASE_DELETE_FAILED',
        },
        500,
      );
    }
  }

  // 4. Delete the Supabase Auth user via the Admin API.
  const { error: deleteUserError } =
    await adminClient.auth.admin.deleteUser(userId);

  if (deleteUserError) {
    return jsonResponse(
      {
        error: `Failed to delete auth account: ${deleteUserError.message}`,
        code: 'AUTH_DELETE_FAILED',
      },
      500,
    );
  }

  return jsonResponse({
    success: true,
    deletedUserId: userId,
    deletedStorageFiles: deletedStorageCount,
  });
});
